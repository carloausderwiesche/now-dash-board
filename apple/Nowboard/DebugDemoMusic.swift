// Debug builds only: a music box filled with made-up songs and a player that makes no sound, for
// screenshots (`-demoMusic true`, and `-musicPlaying true` to show it playing). Nothing is read from
// the real music folder and nothing is written into the person's settings.

#if DEBUG && os(macOS)
    import Foundation
    import NowboardKit

    @MainActor
    enum DebugDemoMusic {
        static var isOn: Bool { DebugSnapshot.argument("demoMusic") == "true" }

        static func makeModel() -> MusicModel {
            let home = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-demo-music-\(UUID().uuidString)")
            let names = DebugSnapshot.argument("musicEmpty") == "true"
                ? []
                : ["Rain on a tin roof", "Deep focus, part 1 of a very long mix with a very long name that must not push the box wider", "Café at night", "Slow piano"]
            return MusicModel(
                player: SilentPlayer(), home: home,
                scan: { _ in names.map { Track(id: "\($0).mp3", title: $0) } }, watchesFolder: false, reveal: { _ in }, savesSettings: false)
        }
    }

    /// Pretends to play.
    @MainActor
    private final class SilentPlayer: MusicPlaying {
        var isPlaying = false
        var hasTrack = false
        var volume: Float = 0.7
        var onFinish: (() -> Void)?
        func load(_ url: URL) throws { hasTrack = true }
        func play() { isPlaying = true }
        func pause() { isPlaying = false }
        func stop() { isPlaying = false; hasTrack = false }
    }
#endif
