// The Music box on the Dashboard: what is playing, play/pause, next, shuffle, volume,
// and a button that shows the music folder in Finder. Drop audio files onto it to add
// them (they are copied into the folder; the originals stay where they are).
// A section like the others (DashboardSection). Colours come only from the theme.

#if os(macOS)
    import NowboardKit
    import SwiftUI

    struct MusicBox: View {
        @Environment(BoardStore.self) private var store
        @Environment(MusicModel.self) private var music
        /// Something is being dragged over the box.
        @State private var dropping = false

        var body: some View {
            let theme = store.theme
            DashboardSection(title: "Music") {
                // The controls stay while a song plays, even if the folder was emptied meanwhile.
                if music.tracks.isEmpty && music.nowPlaying == nil {
                    empty(theme)
                } else {
                    player(theme)
                }
                if let notice = music.notice {
                    Text(notice)
                        .font(theme.font(12))
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // A dashed ring shows where to let go.
            .padding(dropping ? 8 : 0)
            .overlay {
                if dropping {
                    RoundedRectangle(cornerRadius: theme.radiusSmall)
                        .strokeBorder(theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
            .animation(.easeOut(duration: 0.15), value: dropping)
            // Files dragged from Finder. `URL` here is a file on disk; the model copies the music ones in.
            .dropDestination(for: URL.self) { urls, _ in
                // A web address dragged from a browser is not a file: refuse it, so the drop doesn't look accepted.
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty else { return false }
                music.add(files)
                return true
            } isTargeted: { dropping = $0 }
            // Looks at the folder whenever the box appears (it is also watched while it is on screen).
            .task { music.rescan() }
        }

        // MARK: Nothing in the folder yet

        private func empty(_ theme: Theme) -> some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("Drop audio files here, or put them in the music folder. mp3, m4a, aac, wav, aiff, flac.")
                    .font(theme.font(14))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                openFolderButton(theme)
            }
        }

        // MARK: A playlist

        private func player(_ theme: Theme) -> some View {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(music.nowPlaying?.title ?? "Nothing playing")
                        .font(theme.font(16, .medium))
                        .foregroundStyle(music.nowPlaying == nil ? theme.muted : theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("\(music.tracks.count) song\(music.tracks.count == 1 ? "" : "s")")
                        .font(theme.font(12))
                        .foregroundStyle(theme.muted)
                }
                .accessibilityElement(children: .combine)
                HStack(spacing: 10) {
                    Button { music.togglePlay() } label: {
                        Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.bg)
                            .frame(width: 40, height: 40)
                            .background(theme.ink, in: Circle())
                    }
                    .buttonStyle(.pointer)
                    .accessibilityLabel(music.isPlaying ? "Pause" : "Play")
                    iconButton(theme, "forward.fill", label: "Next song") { music.next() }
                    iconButton(theme, "shuffle", label: "Shuffle", on: music.shuffle) { music.toggleShuffle() }
                        .accessibilityValue(music.shuffle ? "On" : "Off")
                    Spacer(minLength: 8)
                    Image(systemName: "speaker.wave.1.fill").font(.system(size: 11)).foregroundStyle(theme.muted)
                    // The sound follows the slider at once; the setting is saved when the finger lets go.
                    Slider(value: Binding(get: { music.volume }, set: { music.setVolume($0, save: false) }), in: 0...1) { editing in
                        if !editing { music.saveVolume() }
                    }
                        .frame(width: 84)
                        .tint(theme.ink)
                        .accessibilityLabel("Volume")
                }
                openFolderButton(theme)
            }
        }

        private func iconButton(_ theme: Theme, _ symbol: String, label: String, on: Bool = false, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(on ? theme.accent : theme.muted)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pointer)
            .accessibilityLabel(label)
            .accessibilityAddTraits(on ? .isSelected : [])
        }

        private func openFolderButton(_ theme: Theme) -> some View {
            Button { music.openFolder() } label: {
                Text("Open folder")
                    .font(theme.font(13, .medium))
                    .foregroundStyle(theme.muted)
                    .underline()
            }
            .buttonStyle(.pointer)
        }
    }
#endif
