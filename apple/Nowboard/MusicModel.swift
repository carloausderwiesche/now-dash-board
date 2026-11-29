// The music, as the app uses it: which folder, which songs, what is playing, the
// buttons. The rules (what is music, what plays next) live in NowboardKit
// (`MusicLibrary`, `MusicQueue`, `MusicFolder`); this class adds what only the app
// can do: the player, the folder on disk and its watcher, and the settings.
//
// Music is on its own. Nothing here knows about the focus session: it neither starts
// nor stops music (a decision of the person, ADR 0022).
//
// Swift note: `@Observable` makes SwiftUI redraw whatever reads these properties when
// they change. `@MainActor` keeps it all on the main thread, where screens live.

#if os(macOS)
    import AppKit
    import NowboardKit
    import Observation

    @MainActor @Observable
    final class MusicModel {
        /// Every song in the folder, sorted.
        private(set) var tracks: [Track] = []
        /// The song loaded in the player (playing or paused), if any.
        private(set) var nowPlaying: Track?
        private(set) var isPlaying = false
        private(set) var shuffle = false
        /// 0 to 1.
        private(set) var volume = 0.7
        /// One line the person should read: a file that couldn't be played, what a drop did. Cleared by the next action.
        private(set) var notice: String?
        /// The music folder in use.
        private(set) var folder: URL

        @ObservationIgnored private let player: any MusicPlaying
        @ObservationIgnored private let home: URL
        @ObservationIgnored private let scan: @Sendable (URL) -> [Track]
        @ObservationIgnored private let watchesFolder: Bool
        @ObservationIgnored private let reveal: (URL) -> Void
        /// False for screenshots of the demo: what the model does isn't written into the person's settings.
        @ObservationIgnored private let savesSettings: Bool
        @ObservationIgnored private var queue = MusicQueue()
        @ObservationIgnored private weak var store: BoardStore?
        @ObservationIgnored private var watcher: FolderWatcher?
        /// Counts rescans: an old scan that finishes after a newer one started is thrown away.
        @ObservationIgnored private var scanNumber = 0
        /// The folder the tracks were read from (to notice a change of folder).
        @ObservationIgnored private var loadedFolder: URL?

        init(
            player: any MusicPlaying, home: URL, scan: @escaping @Sendable (URL) -> [Track] = { MusicLibrary.scan(folder: $0) },
            watchesFolder: Bool = true, reveal: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
            savesSettings: Bool = true
        ) {
            self.savesSettings = savesSettings
            self.player = player
            self.home = home
            self.scan = scan
            self.watchesFolder = watchesFolder
            self.reveal = reveal
            folder = MusicFolder.defaultFolder(home: home)
            player.onFinish = { [weak self] in self?.songEnded() }
        }

        // MARK: - Starting up

        /// Connects to the settings and reads the folder. Safe to call again (it does nothing the second time).
        func attach(to store: BoardStore) async {
            guard self.store == nil else { return }
            self.store = store
            volume = min(1, max(0, store.settings.musicVolume))
            shuffle = store.settings.musicShuffle
            player.volume = Float(volume)
            await reload()
        }

        /// Reads the folder named in the settings (the default one if none) and starts watching it. Called at the
        /// start and when the setting changes. A new folder stops what was playing: those songs aren't in it.
        func reload() async {
            let chosen = store?.settings.musicFolder.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            let wanted = chosen ?? MusicFolder.defaultFolder(home: home)
            if loadedFolder != nil, loadedFolder != wanted {
                stop()
                queue = MusicQueue()
            }
            folder = wanted
            do {
                // The default folder is made on first use; one the person chose is made too if it has gone.
                try MusicFolder.ensureExists(wanted)
                notice = nil
            } catch {
                notice = "Couldn't make the music folder: \(error.localizedDescription)"
            }
            if watchesFolder {
                watcher?.stop()
                watcher = FolderWatcher(url: wanted) { [weak self] in self?.rescan() }
            }
            await refresh()
            loadedFolder = wanted
        }

        /// Looks at the folder again (also the watcher's job; this is for the "Refresh" button and for appearing).
        func rescan() { Task { await refresh() } }

        func refresh() async {
            scanNumber += 1
            let mine = scanNumber
            let folder = folder, scan = scan
            // Reading a big folder takes a moment: off the main thread.
            let found = await Task.detached { scan(folder) }.value
            guard mine == scanNumber else { return }
            tracks = found
            if queue.tracks.isEmpty && queue.currentID == nil {
                // First time: pick up the remembered song and the shuffle setting.
                queue = MusicQueue(tracks: found, shuffle: shuffle, current: store?.settings.musicLastTrack)
            } else {
                queue.update(tracks: found)
            }
            // Everything was removed while a song was loaded: let it finish, nothing else to do.
        }

        // MARK: - The buttons

        func togglePlay() {
            notice = nil
            if isPlaying {
                player.pause()
                isPlaying = false
            } else if player.hasTrack {
                player.play()
                isPlaying = true
            } else {
                // Nothing loaded: start with the remembered song, or the first.
                if let remembered = queue.current, start(remembered) { return }
                advance()
            }
        }

        func next() {
            notice = nil
            advance()
        }

        func toggleShuffle() {
            notice = nil
            shuffle.toggle()
            queue.setShuffle(shuffle)
            if savesSettings { store?.settings.musicShuffle = shuffle }
        }

        /// `save: false` while the slider is being dragged (the settings are written when it is let go: `saveVolume`).
        func setVolume(_ value: Double, save: Bool = true) {
            volume = min(1, max(0, value))
            player.volume = Float(volume)
            if save { saveVolume() }
        }

        func saveVolume() {
            if savesSettings { store?.settings.musicVolume = volume }
        }

        /// Shows the folder in Finder, making it first if it isn't there.
        func openFolder() {
            try? MusicFolder.ensureExists(folder)
            reveal(folder)
        }

        /// Files dropped onto the Music box: copied into the folder (never moved), then the folder is read again.
        func add(_ urls: [URL]) {
            let folder = folder
            notice = nil
            Task {
                let report = await Task.detached { MusicFolder.copyIn(urls, to: folder) }.value
                await refresh()
                notice = Self.summary(report)
            }
        }

        /// One line for what a drop did.
        static func summary(_ report: MusicFolder.CopyReport) -> String? {
            var parts: [String] = []
            if !report.copied.isEmpty { parts.append("Added \(report.copied.count) song\(report.copied.count == 1 ? "" : "s")") }
            if let first = report.skipped.first {
                let more = report.skipped.count > 1 ? " (and \(report.skipped.count - 1) more)" : ""
                parts.append("\(first.name): \(first.reason)\(more)")
            }
            return parts.isEmpty ? nil : parts.joined(separator: ". ")
        }

        // MARK: - Playing

        /// Plays the next song of the queue; a song that can't be played is skipped, and if none can the music stops.
        private func advance() {
            var failed: [String] = []
            // Each track is tried at most once per press, so a folder of broken files can't loop forever.
            for _ in 0..<max(1, queue.tracks.count) {
                guard let track = queue.next() else { break }
                if start(track) { return }
                failed.append(track.title)
            }
            if let name = failed.first { notice = "Couldn't play \(name)\(failed.count > 1 ? " (and \(failed.count - 1) more)" : "")" }
            stop()
        }

        /// Loads and plays one song. False if it can't be played.
        @discardableResult
        private func start(_ track: Track) -> Bool {
            let url = folder.appendingPathComponent(track.id)
            do {
                try player.load(url)
            } catch {
                return false
            }
            player.volume = Float(volume)
            player.play()
            nowPlaying = track
            isPlaying = true
            if savesSettings { store?.settings.musicLastTrack = track.id }
            return true
        }

        /// The song played to its end: the next one, as long as there is one (loop is on, so there is).
        private func songEnded() {
            advance()
        }

        private func stop() {
            player.stop()
            nowPlaying = nil
            isPlaying = false
        }
    }
#endif
