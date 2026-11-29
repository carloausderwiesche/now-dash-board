// Playing one audio file: the small piece of the music feature that touches the
// sound system. `MusicModel` talks to it through the `MusicPlaying` protocol,
// so tests give the model a fake player and no sound is made.
//
// Swift note: a `protocol` lists what a type must be able to do. `any MusicPlaying`
// means "some type that does": the real player here, or a fake in a test.

#if os(macOS)
    import AVFoundation
    import Foundation

    @MainActor
    protocol MusicPlaying: AnyObject {
        /// Sound is coming out right now.
        var isPlaying: Bool { get }
        /// A file is loaded (playing or paused), so `play()` continues it.
        var hasTrack: Bool { get }
        /// 0 (silent) to 1 (full). Applies to the loaded file and the ones loaded after.
        var volume: Float { get set }
        /// Told when the loaded file has played to its end (or couldn't be played on).
        var onFinish: (() -> Void)? { get set }
        /// Loads a file, replacing the one before. Throws if it can't be played (damaged, not audio).
        func load(_ url: URL) throws
        func play()
        func pause()
        func stop()
    }

    /// The real player: Apple's `AVAudioPlayer`, which plays mp3, m4a, aac, wav, aiff, caf and flac.
    /// No network and no permission is involved: it reads a file from disk.
    @MainActor
    final class AVMusicPlayer: NSObject, MusicPlaying, AVAudioPlayerDelegate {
        private var player: AVAudioPlayer?
        var volume: Float = 0.7 { didSet { player?.volume = volume } }
        var onFinish: (() -> Void)?
        var isPlaying: Bool { player?.isPlaying ?? false }
        var hasTrack: Bool { player != nil }

        func load(_ url: URL) throws {
            player?.stop()
            player = nil
            let next = try AVAudioPlayer(contentsOf: url)
            next.delegate = self
            next.volume = volume
            next.prepareToPlay()
            player = next
        }

        func play() { player?.play() }
        func pause() { player?.pause() }
        func stop() {
            player?.stop()
            player = nil
        }

        // The system calls these, possibly off the main thread; hop to it before touching anything.
        nonisolated func audioPlayerDidFinishPlaying(_ finished: AVAudioPlayer, successfully flag: Bool) {
            // Only the player's identity crosses over to the main thread, not the player itself.
            let id = ObjectIdentifier(finished)
            Task { @MainActor [weak self] in
                // A player that was replaced meanwhile is not ours any more.
                guard let self, let current = self.player, ObjectIdentifier(current) == id else { return }
                self.onFinish?()
            }
        }

        nonisolated func audioPlayerDecodeErrorDidOccur(_ finished: AVAudioPlayer, error: Error?) {
            let id = ObjectIdentifier(finished)
            Task { @MainActor [weak self] in
                guard let self, let current = self.player, ObjectIdentifier(current) == id else { return }
                self.onFinish?()
            }
        }
    }
#endif
