// The music folder, as plain rules (ADR 0022): which files count as music,
// how they are sorted, and how files dropped onto the Music box get into the
// folder. Nothing here plays anything; the app does that with AVFoundation.

import Foundation

/// One song: the file's path inside the music folder, and the name to show.
public struct Track: Equatable, Hashable, Sendable, Identifiable {
    /// The path relative to the music folder (`Ambient/Rain.mp3`). It is the track's identity: it is what the
    /// app remembers as the last track.
    public let id: String
    /// The file name without its ending (`Rain`).
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

public enum MusicLibrary {
    /// The endings the app plays. AVFoundation on the Mac plays all of these (checked for wav, aiff, m4a, aac,
    /// caf and flac with generated files; mp3 is documented but wasn't checked here, no encoder at hand).
    public static let extensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "caf", "flac"]

    /// Most files read from a folder: a ceiling so a huge folder can't make a scan slow.
    public static let maxTracks = 5000

    /// Whether a file name is music: a supported ending (capitals don't matter), and not a hidden file.
    /// Hidden names are skipped on purpose: the Mac leaves `._Song.mp3` helper files on some disks, and a
    /// copy in progress is written to a hidden name (see `MusicFolder.copyIn`).
    public static func isMusic(fileName: String) -> Bool {
        guard !fileName.hasPrefix(".") else { return false }
        guard let dot = fileName.lastIndex(of: "."), dot != fileName.startIndex else { return false }
        return extensions.contains(fileName[fileName.index(after: dot)...].lowercased())
    }

    /// The track for a relative path, or nil if it isn't music.
    public static func track(forPath path: String) -> Track? {
        let parts = path.split(separator: "/").map(String.init)
        guard let name = parts.last, !parts.contains(where: { $0.hasPrefix(".") }), isMusic(fileName: name),
            let dot = name.lastIndex(of: ".")
        else { return nil }
        return Track(id: parts.joined(separator: "/"), title: String(name[..<dot]))
    }

    /// Tracks from relative paths: music only, each path once, in the order Finder shows (`Track 2` before
    /// `Track 10`, capitals ignored).
    public static func tracks(fromPaths paths: [String]) -> [Track] {
        var seen = Set<String>()
        var result: [Track] = []
        for path in paths {
            guard let track = track(forPath: path), seen.insert(track.id).inserted else { continue }
            result.append(track)
        }
        return result.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    /// Every music file in a folder and its subfolders. Hidden files and folders are skipped, and so are symbolic
    /// links (an alias could point anywhere). A folder that can't be read gives no tracks.
    public static func scan(folder: URL) -> [Track] {
        // A music folder that is itself a link (to another disk, say) is followed, like `copyIn` does.
        let root = folder.resolvingSymlinksInPath().standardizedFileURL
        guard
            let walker = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }
        var paths: [String] = []
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            paths.append(String(url.standardizedFileURL.path.dropFirst(root.path.count + 1)))
            if paths.count >= maxTracks { break }
        }
        return tracks(fromPaths: paths)
    }
}

// MARK: - The folder itself

public enum MusicFolder {
    /// `~/Music/Nowboard`, the default.
    public static func defaultFolder(home: URL) -> URL {
        home.appendingPathComponent("Music", isDirectory: true).appendingPathComponent("Nowboard", isDirectory: true)
    }

    /// Makes the folder if it isn't there (first use).
    public static func ensureExists(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// What happened to the files dropped onto the Music box.
    public struct CopyReport: Equatable, Sendable {
        /// Paths (relative to the folder) of the files that were copied in.
        public var copied: [String] = []
        /// Files that were not copied, with a sentence saying why.
        public var skipped: [(name: String, reason: String)] = []

        public static func == (a: CopyReport, b: CopyReport) -> Bool {
            a.copied == b.copied && a.skipped.map(\.name) == b.skipped.map(\.name) && a.skipped.map(\.reason) == b.skipped.map(\.reason)
        }
    }

    /// Copies dropped music files into the folder. **Copies only**: the originals are never moved, changed or
    /// deleted. A dropped folder brings its music files along, into a subfolder of the same name. A file that
    /// would overwrite another gets `(2)`, `(3)`… in its name instead, so nothing already in the folder is ever
    /// replaced. Each file is written under a hidden name first and renamed when complete, so the folder is never
    /// seen with half a song in it.
    public static func copyIn(_ sources: [URL], to folder: URL) -> CopyReport {
        var report = CopyReport()
        let fm = FileManager.default
        let root = folder.resolvingSymlinksInPath().standardizedFileURL

        func skip(_ url: URL, _ reason: String) { report.skipped.append((url.lastPathComponent, reason)) }

        /// Copies one file to `relative` (a path inside the folder); returns the path it got.
        func copyFile(_ url: URL, as relative: String) -> String? {
            let parts = relative.split(separator: "/").map(String.init)
            guard let name = parts.last, !parts.contains(where: { $0 == ".." || $0.hasPrefix(".") }) else {
                skip(url, "its name can't be used")
                return nil
            }
            let directory = parts.dropLast().reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
            do {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
                // The same song already there under this name (same size, same bytes): nothing to add.
                let existing = directory.appendingPathComponent(name)
                if fm.fileExists(atPath: existing.path), fm.contentsEqual(atPath: url.path, andPath: existing.path) {
                    skip(url, "it is already in the music folder")
                    return nil
                }
                let target = uniqueURL(for: name, in: directory)
                let temporary = directory.appendingPathComponent(".\(UUID().uuidString).part")
                do {
                    try fm.copyItem(at: url, to: temporary)
                    try fm.moveItem(at: temporary, to: target)
                } catch {
                    try? fm.removeItem(at: temporary)  // no half-copied file is left behind
                    throw error
                }
                return parts.dropLast().joined(separator: "/") + (parts.count > 1 ? "/" : "") + target.lastPathComponent
            } catch {
                skip(url, "couldn't be copied: \(error.localizedDescription)")
                return nil
            }
        }

        for original in sources {
            guard original.isFileURL else { skip(original, "not a file"); continue }
            // A link is followed to the real file: copying the link would copy a pointer, not the song.
            let url = original.resolvingSymlinksInPath().standardizedFileURL
            if (url.path + "/").hasPrefix(root.path + "/") {
                skip(original, "it is already in the music folder")
                continue
            }
            // Dropping a folder that contains the music folder (`~/Music`) would copy the library into itself.
            if (root.path + "/").hasPrefix(url.path + "/") {
                skip(original, "it contains the music folder")
                continue
            }
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { skip(original, "it doesn't exist"); continue }
            if isDirectory.boolValue {
                let base = url.lastPathComponent
                var found = 0
                if let walker = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                    for case let file as URL in walker {
                        guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                            MusicLibrary.isMusic(fileName: file.lastPathComponent)
                        else { continue }
                        found += 1
                        if found > MusicLibrary.maxTracks { break }
                        let inside = String(file.standardizedFileURL.path.dropFirst(url.path.count + 1))
                        if let done = copyFile(file, as: base + "/" + inside) { report.copied.append(done) }
                    }
                }
                if found == 0 { skip(original, "no music files in it") }
                continue
            }
            guard MusicLibrary.isMusic(fileName: url.lastPathComponent) else {
                skip(original, "not a supported audio file (\(MusicLibrary.extensions.sorted().joined(separator: ", ")))")
                continue
            }
            if let done = copyFile(url, as: url.lastPathComponent) { report.copied.append(done) }
        }
        return report
    }

    /// `Song.mp3`, or `Song (2).mp3`, `Song (3).mp3`… if the name is taken.
    static func uniqueURL(for name: String, in directory: URL) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(name)
        guard fm.fileExists(atPath: candidate.path) || (try? fm.destinationOfSymbolicLink(atPath: candidate.path)) != nil else { return candidate }
        let dot = name.lastIndex(of: ".") ?? name.endIndex
        let stem = String(name[..<dot]), ending = String(name[dot...])
        var n = 2
        repeat {
            candidate = directory.appendingPathComponent("\(stem) (\(n))\(ending)")
            n += 1
        } while fm.fileExists(atPath: candidate.path) || (try? fm.destinationOfSymbolicLink(atPath: candidate.path)) != nil
        return candidate
    }
}
