// The music rules: which files are music, how they are sorted, the order they play in (in order and
// shuffled), and copying dropped files into the folder. Temporary folders only.

import Foundation
import Testing

@testable import NowboardKit

/// A random number generator that always gives the same numbers for the same seed (SplitMix64), so a "shuffled"
/// order can be written down in a test.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private func tracks(_ names: String...) -> [Track] { names.map { Track(id: "\($0).mp3", title: $0) } }

private func temp() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-music-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func write(_ root: URL, _ path: String, _ text: String = "x") throws {
    let url = root.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
}

// MARK: - Which files are music

@Test func onlyAudioEndingsAreMusicWhateverTheCapitals() {
    for name in ["a.mp3", "a.M4A", "a.aac", "a.WAV", "a.aiff", "a.aif", "a.caf", "a.Flac", "two.dots.mp3"] {
        #expect(MusicLibrary.isMusic(fileName: name), "\(name)")
    }
    for name in ["a.txt", "a.mp3.txt", "a", "mp3", ".mp3", "a.mp4", "a.ogg", "a.", "a.mp3 "] {
        #expect(!MusicLibrary.isMusic(fileName: name), "\(name)")
    }
}

@Test func hiddenFilesAndFilesInHiddenFoldersAreNotMusic() {
    #expect(MusicLibrary.track(forPath: "._Song.mp3") == nil)  // the Mac's helper file on some disks
    #expect(MusicLibrary.track(forPath: ".Trash/Song.mp3") == nil)
    #expect(MusicLibrary.track(forPath: "Album/.part.mp3") == nil)
    #expect(MusicLibrary.track(forPath: "Album/Song.mp3") == Track(id: "Album/Song.mp3", title: "Song"))
}

@Test func tracksAreSortedLikeFinderAndEachOnlyOnce() {
    let found = MusicLibrary.tracks(fromPaths: ["Track 10.mp3", "track 2.mp3", "Track 1.mp3", "notes.txt", "Track 1.mp3", "B/z.m4a", "A/y.flac"])
    #expect(found.map(\.id) == ["A/y.flac", "B/z.m4a", "Track 1.mp3", "track 2.mp3", "Track 10.mp3"])
}

@Test func scanningAFolderFindsMusicInSubfoldersAndSkipsTheRest() throws {
    let root = try temp(); defer { try? FileManager.default.removeItem(at: root) }
    try write(root, "a.mp3"); try write(root, "Album/b.flac"); try write(root, "readme.txt"); try write(root, ".hidden/c.mp3"); try write(root, "._d.mp3")
    // A link to a file elsewhere is not followed.
    let outside = try temp(); defer { try? FileManager.default.removeItem(at: outside) }
    try write(outside, "x.mp3")
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link.mp3"), withDestinationURL: outside.appendingPathComponent("x.mp3"))
    #expect(MusicLibrary.scan(folder: root).map(\.id) == ["a.mp3", "Album/b.flac"])
    #expect(MusicLibrary.scan(folder: root.appendingPathComponent("missing")).isEmpty)
}

// MARK: - The default folder

@Test func theDefaultFolderIsMusicNowboardAndIsMadeOnFirstUse() throws {
    let home = try temp(); defer { try? FileManager.default.removeItem(at: home) }
    let folder = MusicFolder.defaultFolder(home: home)
    #expect(folder.path == home.appendingPathComponent("Music/Nowboard").path)
    try MusicFolder.ensureExists(folder)
    try MusicFolder.ensureExists(folder)  // twice is fine
    var isDirectory: ObjCBool = false
    #expect(FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) && isDirectory.boolValue)
}

// MARK: - The order, not shuffled

@Test func inOrderThePlaylistGoesThroughAndStartsAgain() {
    var queue = MusicQueue(tracks: tracks("a", "b", "c"))
    #expect(queue.current == nil)
    let result1 = queue.next()?.title
    #expect(result1 == "a")
    let result2 = queue.next()?.title
    #expect(result2 == "b")
    let result3 = queue.next()?.title
    #expect(result3 == "c")
    let result4 = queue.next()?.title
    #expect(result4 == "a")  // loops by default
    #expect(queue.current?.title == "a")
}

@Test func withoutLoopThePlaylistStopsAtTheEnd() {
    var queue = MusicQueue(tracks: tracks("a", "b"), loop: false)
    let result5 = queue.next()?.title
    #expect(result5 == "a")
    let result6 = queue.next()?.title
    #expect(result6 == "b")
    let result7 = queue.next()
    #expect(result7 == nil)
    #expect(queue.current?.title == "b")  // nothing changed
}

@Test func anEmptyLibraryHasNoNextAndOneTrackLoopsToItself() {
    var none = MusicQueue()
    let result8 = none.next()
    #expect(result8 == nil)
    var one = MusicQueue(tracks: tracks("a"))
    let result9 = one.next()?.title
    #expect(result9 == "a")
    let result10 = one.next()?.title
    #expect(result10 == "a")
}

@Test func choosingATrackContinuesFromIt() {
    var queue = MusicQueue(tracks: tracks("a", "b", "c", "d"))
    let result11 = queue.select("b.mp3")
    #expect(result11)
    #expect(queue.current?.title == "b")
    let result12 = queue.next()?.title
    #expect(result12 == "c")
    let result13 = queue.select("zzz.mp3")
    #expect(!result13)
    #expect(queue.current?.title == "c")  // an unknown track changes nothing
}

@Test func theRememberedLastTrackIsCurrentAtStart() {
    var queue = MusicQueue(tracks: tracks("a", "b", "c"), current: "b.mp3")
    #expect(queue.current?.title == "b")
    let result14 = queue.next()?.title
    #expect(result14 == "c")
    let gone = MusicQueue(tracks: tracks("a", "b"), current: "zzz.mp3")  // it was deleted since
    #expect(gone.current == nil)
}

// MARK: - Shuffle

@Test func shuffleVisitsEveryTrackOncePerRoundBeforeRepeating() {
    var generator = Seeded(7)
    let names = (1...12).map { "t\($0)" }
    var queue = MusicQueue(tracks: names.map { Track(id: "\($0).mp3", title: $0) }, shuffle: true, using: &generator)
    var previous: String?
    for round in 1...5 {
        var seen: [String] = []
        for _ in names {
            let track = queue.next(using: &generator)!
            seen.append(track.id)
        }
        #expect(Set(seen).count == names.count, "round \(round) has repeats: \(seen)")
        if let previous { #expect(seen[0] != previous, "the round line repeated \(previous)") }
        previous = seen.last
    }
}

@Test func theSameSeedGivesTheSameShuffle() {
    func run() -> [String] {
        var g = Seeded(42)
        var q = MusicQueue(tracks: tracks("a", "b", "c", "d", "e"), shuffle: true, using: &g)
        return (0..<5).map { _ in q.next(using: &g)!.title }
    }
    #expect(run() == run())
    var g = Seeded(1)
    var q = MusicQueue(tracks: tracks("a", "b", "c", "d", "e", "f", "g", "h"), shuffle: true, using: &g)
    let order = (0..<8).map { _ in q.next(using: &g)!.title }
    #expect(order != ["a", "b", "c", "d", "e", "f", "g", "h"])  // really shuffled
}

@Test func choosingATrackInShuffleCountsItAsPlayedFirst() {
    var generator = Seeded(3)
    var queue = MusicQueue(tracks: tracks("a", "b", "c", "d"), shuffle: true)
    let result15 = queue.select("c.mp3", using: &generator)
    #expect(result15)
    var rest: [String] = []
    for _ in 0..<3 { rest.append(queue.next(using: &generator)!.title) }
    #expect(Set(rest) == ["a", "b", "d"])  // c is not played again in this round
}

@Test func turningShuffleOnOrOffKeepsTheCurrentTrack() {
    var generator = Seeded(9)
    var queue = MusicQueue(tracks: tracks("a", "b", "c", "d"))
    _ = queue.next(using: &generator)
    _ = queue.next(using: &generator)  // b
    queue.setShuffle(true, using: &generator)
    #expect(queue.current?.title == "b" && queue.shuffle)
    var rest: [String] = []
    // a was already played this round, so only c and d are left before a new round starts.
    for _ in 0..<2 { rest.append(queue.next(using: &generator)!.title) }
    #expect(Set(rest) == ["c", "d"])
    queue.setShuffle(false, using: &generator)
    let after = queue.current!.title
    let following = queue.next(using: &generator)!.title
    #expect(following == ["a": "b", "b": "c", "c": "d", "d": "a"][after]!)  // back in order, from where it is
}

@Test func shuffleOnWithNothingPlayedYetStartsAShuffledRound() {
    var generator = Seeded(5)
    var queue = MusicQueue(tracks: tracks("a", "b", "c", "d", "e", "f"))
    queue.setShuffle(true, using: &generator)
    let order = (0..<6).map { _ in queue.next(using: &generator)!.title }
    #expect(Set(order).count == 6)
}

// MARK: - A library that changes

@Test func newFilesJoinTheRestOfTheRoundAndRemovedOnesNeverPlay() {
    var generator = Seeded(11)
    var queue = MusicQueue(tracks: tracks("a", "b", "c", "d"), shuffle: true)
    let first = queue.next(using: &generator)!
    // `e` arrives, and one track that has not been played yet is deleted.
    let notPlayedYet = ["a", "b", "c", "d"].map { "\($0).mp3" }.first { $0 != first.id }!
    queue.update(tracks: tracks("a", "b", "c", "d", "e").filter { $0.id != notPlayedYet }, using: &generator)
    var rest: [String] = []
    for _ in 0..<3 { rest.append(queue.next(using: &generator)!.id) }
    // The rest of the round: the three other present tracks, each once; the deleted one never, the new one yes.
    #expect(!rest.contains(notPlayedYet) && !rest.contains(first.id))
    #expect(Set(rest).count == 3 && Set(rest + [first.id]) == Set(["a.mp3", "b.mp3", "c.mp3", "d.mp3", "e.mp3"]).subtracting([notPlayedYet]))
}

@Test func whenTheCurrentTrackIsDeletedMidPlayTheQueueCarriesOn() {
    var queue = MusicQueue(tracks: tracks("a", "b", "c"))
    _ = queue.next()  // a
    _ = queue.next()  // b
    queue.update(tracks: tracks("a", "c"))
    #expect(queue.current == nil)  // b is gone; the player may still be playing it
    let result16 = queue.next()?.title
    #expect(result16 == "c")
    let result17 = queue.next()?.title
    #expect(result17 == "a")
}

@Test func aNewFileInOrderTakesItsSortedPlace() {
    var queue = MusicQueue(tracks: tracks("a", "c"))
    _ = queue.next()  // a
    queue.update(tracks: tracks("a", "b", "c"))
    let result18 = queue.next()?.title
    #expect(result18 == "b")
}

// MARK: - Dropping files in

@Test func droppedMusicIsCopiedAndTheOriginalIsLeftAlone() throws {
    let source = try temp(), folder = try temp()
    defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: folder) }
    try write(source, "Song.mp3", "AUDIO")
    let report = MusicFolder.copyIn([source.appendingPathComponent("Song.mp3")], to: folder)
    #expect(report.copied == ["Song.mp3"] && report.skipped.isEmpty)
    #expect(try String(contentsOf: folder.appendingPathComponent("Song.mp3"), encoding: .utf8) == "AUDIO")
    #expect(try String(contentsOf: source.appendingPathComponent("Song.mp3"), encoding: .utf8) == "AUDIO")  // still there, unchanged
    // Nothing was left behind under a temporary name.
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Song.mp3"])
}

@Test func aSongAlreadyInTheFolderIsNeverReplaced() throws {
    let source = try temp(), folder = try temp()
    defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: folder) }
    try write(folder, "Song.mp3", "OLD"); try write(source, "Song.mp3", "NEW")
    let first = MusicFolder.copyIn([source.appendingPathComponent("Song.mp3")], to: folder)
    let second = MusicFolder.copyIn([source.appendingPathComponent("Song.mp3")], to: folder)
    #expect(first.copied == ["Song (2).mp3"] && second.copied == ["Song (3).mp3"])
    #expect(try String(contentsOf: folder.appendingPathComponent("Song.mp3"), encoding: .utf8) == "OLD")
}

@Test func otherFilesAreSkippedWithAReason() throws {
    let source = try temp(), folder = try temp()
    defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: folder) }
    try write(source, "notes.txt")
    let report = MusicFolder.copyIn([source.appendingPathComponent("notes.txt"), source.appendingPathComponent("gone.mp3"), URL(string: "https://example.com/a.mp3")!], to: folder)
    #expect(report.copied.isEmpty)
    #expect(report.skipped.count == 3)
    #expect(report.skipped[0].reason.contains("not a supported audio file"))
    #expect(report.skipped[1].reason.contains("doesn't exist"))
    #expect(report.skipped[2].reason.contains("not a file"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
}

@Test func aDroppedFolderBringsItsMusicIntoASubfolderOfTheSameName() throws {
    let source = try temp(), folder = try temp()
    defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: folder) }
    try write(source, "Album/01.mp3"); try write(source, "Album/Disc 2/02.flac"); try write(source, "Album/cover.jpg"); try write(source, "Album/.hidden.mp3")
    let report = MusicFolder.copyIn([source.appendingPathComponent("Album")], to: folder)
    #expect(Set(report.copied) == ["Album/01.mp3", "Album/Disc 2/02.flac"])
    #expect(MusicLibrary.scan(folder: folder).map(\.id) == ["Album/01.mp3", "Album/Disc 2/02.flac"])
    // A folder with no music is reported, not silently ignored.
    let empty = try temp(); defer { try? FileManager.default.removeItem(at: empty) }
    try write(empty, "Pics/a.jpg")
    #expect(MusicFolder.copyIn([empty.appendingPathComponent("Pics")], to: folder).skipped.first?.reason == "no music files in it")
}

@Test func droppingAFolderThatContainsTheMusicFolderDoesNotCopyTheLibraryIntoItself() throws {
    let parent = try temp(); defer { try? FileManager.default.removeItem(at: parent) }
    let folder = parent.appendingPathComponent("Nowboard")
    try write(parent, "other.mp3"); try write(folder, "a.mp3")
    let report = MusicFolder.copyIn([parent], to: folder)
    #expect(report.copied.isEmpty && report.skipped.first?.reason == "it contains the music folder")
    #expect(MusicLibrary.scan(folder: folder).map(\.id) == ["a.mp3"])
}

@Test func aMusicFolderThatIsALinkIsFollowedWhenScanning() throws {
    let real = try temp(), holder = try temp()
    defer { try? FileManager.default.removeItem(at: real); try? FileManager.default.removeItem(at: holder) }
    try write(real, "a.mp3")
    let link = holder.appendingPathComponent("Nowboard")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    #expect(MusicLibrary.scan(folder: link).map(\.id) == ["a.mp3"])
}

@Test func theSameSongDroppedTwiceIsNotCopiedTwiceButADifferentOneWithTheSameNameIs() throws {
    let source = try temp(), folder = try temp()
    defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: folder) }
    try write(source, "Song.mp3", "AUDIO")
    let first = MusicFolder.copyIn([source.appendingPathComponent("Song.mp3")], to: folder)
    let again = MusicFolder.copyIn([source.appendingPathComponent("Song.mp3")], to: folder)
    #expect(first.copied == ["Song.mp3"] && again.copied.isEmpty && again.skipped.first?.reason == "it is already in the music folder")
    try write(source, "Song.mp3", "OTHER")  // same name, other content: kept next to the first
    #expect(MusicFolder.copyIn([source.appendingPathComponent("Song.mp3")], to: folder).copied == ["Song (2).mp3"])
}

@Test func turningShuffleOnMidRoundKeepsWhatWasAlreadyPlayed() {
    var generator = Seeded(21)
    var queue = MusicQueue(tracks: tracks("a", "b", "c", "d", "e", "f"))
    var played: [String] = []
    for _ in 0..<4 { played.append(queue.next(using: &generator)!.id) }
    queue.setShuffle(false, using: &generator)
    queue.setShuffle(true, using: &generator)
    var rest: [String] = []
    for _ in 0..<2 { rest.append(queue.next(using: &generator)!.id) }
    #expect(Set(rest).isDisjoint(with: Set(played)) && Set(rest + played).count == 6, "\(played) then \(rest)")
}

@Test func aLinkIsFollowedToTheRealFileAndAFileFromTheFolderItselfIsNotCopiedOntoItself() throws {
    let source = try temp(), folder = try temp()
    defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: folder) }
    try write(source, "Real.mp3", "AUDIO")
    try FileManager.default.createSymbolicLink(at: source.appendingPathComponent("Alias.mp3"), withDestinationURL: source.appendingPathComponent("Real.mp3"))
    let report = MusicFolder.copyIn([source.appendingPathComponent("Alias.mp3")], to: folder)
    #expect(report.copied == ["Real.mp3"])  // the copy is the song, under its real name
    var isLink = true
    isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: folder.appendingPathComponent("Real.mp3").path)) != nil
    #expect(!isLink)
    let again = MusicFolder.copyIn([folder.appendingPathComponent("Real.mp3")], to: folder)
    #expect(again.copied.isEmpty && again.skipped.first?.reason == "it is already in the music folder")
}
