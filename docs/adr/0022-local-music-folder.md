# 0022. Music is a folder of audio files on the Mac

- **Date:** 2026-11-29
- **Status:** Proposed

## Context

The Dashboard should have a Music box for working to. The first idea was a radio stream (SomaFM), then YouTube, because the person finds good focus music there. The person's own call, after seeing the YouTube conditions, was to put music in by hand: download it and drop it in.

What the YouTube idea ran into, found by reading the terms and testing in a web view (not shipped):
- YouTube's developer policies say a player must stay displayed on screen (III.I.9), must not be obscured or modified (III.I.4, III.I.6) and its ads must not be touched (III.I.5); copies of the audio-visual content may not be stored or its audio separated (III.E.1, III.I.7). So there is no hidden or audio-only playback of YouTube.
- A video can refuse to be embedded (error codes 101 and 150).
- Site blocking during a focus session puts `youtube.com`, `www.youtube.com`, `m.youtube.com` and `youtu.be` into the hosts file. The embedded player itself worked without them, but the documented control script needs `www.youtube.com`, so play and pause would break during a session.

A folder of the person's own files has none of these limits.

## Decision

The Music box plays **audio files from a folder**: `~/Music/Nowboard` by default (made on first use), or any folder chosen in Settings. The person puts files in with Finder or by dropping them onto the box, which **copies** them in (it never moves or deletes the originals and never replaces a file already in the folder).

- Formats: mp3, m4a, aac, wav, aiff/aif, caf, flac, whatever the extension's capitals. They are played by Apple's `AVAudioPlayer`. wav, aiff, m4a, aac, caf and flac were checked with generated files; mp3 is a documented format and was not checked here (no encoder at hand).
- What plays next is a pure, tested rule in NowboardKit (`MusicQueue`): in order or shuffled, loop on. Shuffled, every song plays once before any plays again, and the first song of a new round is never the one that just played.
- The folder is read again when it changes (a folder watcher), when the box appears, and after a drop. Hidden files, links and the Mac's `._` helper files are skipped; a damaged file is skipped with a message.
- The song's name is the **file name**. Tags inside the file (title, artist) are not read.
- Volume, shuffle and the last song are remembered in the settings. Playing never starts by itself.
- **Music is separate from the focus session.** Starting, pausing or finishing a session does not start, pause or change the music, and the music code does not refer to the session (a test checks that).
- No network and no new permission: the app is not sandboxed (ADR 0009), and reading files in the person's folder needs nothing more. The default folder is in `~/Music`; whether macOS asks for permission on first access to that folder was not tested on a real Mac here.

## Alternatives considered

- **YouTube in an embedded player:** the conditions above; it needs a visible player, can fail per video, and breaks under site blocking.
- **A radio stream (SomaFM):** the original plan. It needs the network, a stream list to keep up to date and the station's terms; the person preferred their own music.
- **Apple Music or Spotify:** need accounts, their own apps or SDKs and subscriptions.
- **Reading tags (title, artist, cover):** nicer names, but asynchronous reading per file and more code; the file name is enough for now.
- **A sandboxed app with a folder bookmark:** not needed while the app is unsandboxed (ADR 0009); it would be if that changes.

## Consequences

- The person has to get the music (download it) and put it in the folder. That is the price of a feature with no accounts, no network and no rules of someone else's.
- Copying large files into the folder happens off the main thread, but a very large library (the scan stops at 5000 files) would be slow to start with.
- Only `AVAudioPlayer`'s formats work. Ogg, opus and wma don't, and are skipped silently by the extension filter.
- The folder watcher reliably sees changes at the top of the folder only, and only while the app runs. A song added to a subfolder by Finder or a sync tool may not show until the box appears again (it is read again then, and after every drop).
- Dropping is careful: the same file twice is skipped, a different file with the same name is kept as `Name (2)`, a folder that contains the music folder is refused, and a failed copy leaves nothing behind. Playing the same song twice because it is in the folder twice under different names is not detected.
- Revisit if the person wants streaming, or playlists and albums as a unit.
