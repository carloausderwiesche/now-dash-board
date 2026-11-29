// The music as the app runs it, with a fake player (no sound) and temporary folders only: the real
// ~/Music is never touched, the home folder is a temporary one.

#if os(macOS)
    import Foundation
    import NowboardKit
    import Testing

    @testable import Nowboard

    /// A player that makes no sound: it only remembers what it was told.
    @MainActor
    private final class FakePlayer: MusicPlaying {
        var isPlaying = false
        var hasTrack = false
        var volume: Float = 0.7
        var onFinish: (() -> Void)?
        var loaded: [String] = []
        /// File names that can't be loaded (damaged).
        var broken: Set<String> = []

        struct Damaged: Error {}
        func load(_ url: URL) throws {
            if broken.contains(url.lastPathComponent) { throw Damaged() }
            loaded.append(url.lastPathComponent)
            hasTrack = true
            isPlaying = false
        }
        func play() { if hasTrack { isPlaying = true } }
        func pause() { isPlaying = false }
        func stop() { isPlaying = false; hasTrack = false }
        /// The song played to its end.
        func finish() { isPlaying = false; onFinish?() }
    }

    private struct Setup {
        let model: MusicModel
        let player: FakePlayer
        let store: BoardStore
        let home: URL
        var folder: URL { MusicFolder.defaultFolder(home: home) }
    }

    @MainActor
    private func setup(songs: [String] = []) async throws -> Setup {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-musichome-\(UUID().uuidString)")
        let tasks = home.appendingPathComponent("tasks")
        try FileManager.default.createDirectory(at: tasks, withIntermediateDirectories: true)
        let folder = MusicFolder.defaultFolder(home: home)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for song in songs {
            let url = folder.appendingPathComponent(song)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "x".write(to: url, atomically: true, encoding: .utf8)
        }
        let store = BoardStore(testFolder: tasks)
        let player = FakePlayer()
        let model = MusicModel(player: player, home: home, watchesFolder: false)
        await model.attach(to: store)
        return Setup(model: model, player: player, store: store, home: home)
    }

    @MainActor private func cleanUp(_ s: Setup) { try? FileManager.default.removeItem(at: s.home) }

    @MainActor @Test func theDefaultFolderIsMadeOnFirstUseAndAnEmptyOneHasNothingToPlay() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-musichome-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let player = FakePlayer()
        let model = MusicModel(player: player, home: home, watchesFolder: false)
        let store = BoardStore(testFolder: home)
        await model.attach(to: store)
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent("Music/Nowboard").path, isDirectory: &isDirectory) && isDirectory.boolValue)
        #expect(model.tracks.isEmpty)
        model.togglePlay()
        model.next()
        #expect(!model.isPlaying && model.nowPlaying == nil && player.loaded.isEmpty)
    }

    @MainActor @Test func playPauseResumeAndNextGoThroughTheSongsAndLoop() async throws {
        let s = try await setup(songs: ["b.mp3", "a.mp3", "c.m4a", "notes.txt"])
        defer { cleanUp(s) }
        #expect(s.model.tracks.map(\.title) == ["a", "b", "c"])
        s.model.togglePlay()
        #expect(s.model.isPlaying && s.model.nowPlaying?.title == "a" && s.player.isPlaying)
        s.model.togglePlay()  // pause
        #expect(!s.model.isPlaying && !s.player.isPlaying && s.model.nowPlaying?.title == "a")
        s.model.togglePlay()  // resume, the same song (not loaded again)
        #expect(s.model.isPlaying && s.player.loaded == ["a.mp3"])
        s.model.next()
        s.model.next()
        #expect(s.model.nowPlaying?.title == "c")
        s.model.next()  // loops
        #expect(s.model.nowPlaying?.title == "a")
        #expect(s.player.loaded == ["a.mp3", "b.mp3", "c.m4a", "a.mp3"])
    }

    @MainActor @Test func aSongThatEndsIsFollowedByTheNextOne() async throws {
        let s = try await setup(songs: ["a.mp3", "b.mp3"])
        defer { cleanUp(s) }
        s.model.togglePlay()
        s.player.finish()
        #expect(s.model.nowPlaying?.title == "b" && s.model.isPlaying && s.player.isPlaying)
        s.player.finish()
        #expect(s.model.nowPlaying?.title == "a")  // round again
    }

    @MainActor @Test func volumeShuffleAndTheLastSongAreRememberedInTheSettings() async throws {
        let s = try await setup(songs: ["a.mp3", "b.mp3", "c.mp3"])
        defer { cleanUp(s) }
        s.model.setVolume(0.3)
        #expect(s.player.volume == 0.3 && s.store.settings.musicVolume == 0.3)
        s.model.setVolume(7)  // out of range is clamped
        #expect(s.store.settings.musicVolume == 1)
        s.model.toggleShuffle()
        #expect(s.model.shuffle && s.store.settings.musicShuffle)
        s.model.toggleShuffle()
        s.model.togglePlay()
        s.model.next()
        #expect(s.store.settings.musicLastTrack == "b.mp3")

        // A new start (a new model on the same settings) comes back with those: same volume, and the next
        // press of play continues from the remembered song, not from the top.
        s.store.settings.musicVolume = 0.4
        let player2 = FakePlayer()
        let again = MusicModel(player: player2, home: s.home, watchesFolder: false)
        await again.attach(to: s.store)
        #expect(player2.volume == 0.4 && again.volume == 0.4)
        again.togglePlay()
        #expect(again.nowPlaying?.title == "b")
        #expect(player2.isPlaying)
    }

    @MainActor @Test func aSongThatCantBePlayedIsSkippedAndIfNoneCanTheMusicStopsWithAMessage() async throws {
        let s = try await setup(songs: ["a.mp3", "b.mp3", "c.mp3"])
        defer { cleanUp(s) }
        s.player.broken = ["a.mp3"]
        s.model.togglePlay()
        #expect(s.model.nowPlaying?.title == "b" && s.model.isPlaying)  // a was skipped

        s.player.broken = ["a.mp3", "b.mp3", "c.mp3"]
        s.model.next()
        #expect(!s.model.isPlaying && s.model.nowPlaying == nil)
        #expect(s.model.notice?.contains("Couldn't play") == true)
    }

    @MainActor @Test func aNewFileInTheFolderShowsUpAfterARescan() async throws {
        let s = try await setup(songs: ["a.mp3"])
        defer { cleanUp(s) }
        try "x".write(to: s.folder.appendingPathComponent("b.flac"), atomically: true, encoding: .utf8)
        await s.model.refresh()
        #expect(s.model.tracks.map(\.title) == ["a", "b"])
        s.model.togglePlay()
        // The playing song is deleted: it carries on playing, and the next press goes to the next one.
        try FileManager.default.removeItem(at: s.folder.appendingPathComponent("a.mp3"))
        await s.model.refresh()
        #expect(s.model.tracks.map(\.title) == ["b"] && s.model.nowPlaying?.title == "a" && s.model.isPlaying)
        s.model.next()
        #expect(s.model.nowPlaying?.title == "b")
    }

    @MainActor @Test func changingTheFolderStopsTheMusicAndReadsTheNewOne() async throws {
        let s = try await setup(songs: ["a.mp3"])
        defer { cleanUp(s) }
        s.model.togglePlay()
        #expect(s.model.isPlaying)
        let other = s.home.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try "x".write(to: other.appendingPathComponent("z.wav"), atomically: true, encoding: .utf8)
        s.store.settings.musicFolder = other.path
        await s.model.reload()
        #expect(s.model.folder.path == other.path)
        #expect(!s.model.isPlaying && s.model.nowPlaying == nil)
        #expect(s.model.tracks.map(\.title) == ["z"])
        // And back to the default.
        s.store.settings.musicFolder = nil
        await s.model.reload()
        #expect(s.model.folder.path == s.folder.path && s.model.tracks.map(\.title) == ["a"])
    }

    @MainActor @Test func droppedFilesAreCopiedInAndTheOriginalsStay() async throws {
        let s = try await setup()
        defer { cleanUp(s) }
        let source = s.home.appendingPathComponent("downloads")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try "AUDIO".write(to: source.appendingPathComponent("Rain.mp3"), atomically: true, encoding: .utf8)
        try "no".write(to: source.appendingPathComponent("cover.jpg"), atomically: true, encoding: .utf8)
        s.model.add([source.appendingPathComponent("Rain.mp3"), source.appendingPathComponent("cover.jpg")])
        for _ in 0..<200 where s.model.tracks.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        for _ in 0..<200 where s.model.notice == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(s.model.tracks.map(\.title) == ["Rain"])
        #expect(s.model.notice?.contains("Added 1 song") == true && s.model.notice?.contains("cover.jpg") == true)
        #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("Rain.mp3").path))  // copied, not moved
    }

    @MainActor @Test func openingTheFolderMakesItAndRevealsIt() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-musichome-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        var shown: [URL] = []
        let model = MusicModel(player: FakePlayer(), home: home, watchesFolder: false, reveal: { shown.append($0) })
        model.openFolder()
        #expect(shown == [MusicFolder.defaultFolder(home: home)])
        #expect(FileManager.default.fileExists(atPath: shown[0].path))
    }

    @MainActor @Test func theMusicModelKnowsNothingAboutTheFocusSession() throws {
        // Music neither starts nor stops with a focus session (ADR 0022). The simplest guard: the music code
        // doesn't mention the focus session at all, so nothing can wire them together by accident.
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<2 { url.deleteLastPathComponent() }
        for name in ["MusicModel.swift", "MusicBox.swift", "MusicPlayer.swift"] {
            let text = try String(contentsOf: url.appendingPathComponent("Nowboard/\(name)"), encoding: .utf8)
            #expect(!text.contains("FocusSession") && !text.contains("focus.session"), "\(name) mentions the focus session")
        }
    }
#endif
