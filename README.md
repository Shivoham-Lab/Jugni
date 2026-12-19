# Jugni

A local-first Flutter music player for Windows and Android by Shivoham Labs. Development preview. See [build instructions](docs/BUILDING.md) for platform limitations and verification.

## Get started

* Windows — extract the complete ZIP from GitHub Releases and launch jugni.exe alongside its DLLs and data directory. Install the x64 Visual C++ redistributable if required.
* Android — choose the APK matching your CPU (usually arm64-v8a). Allow installation from the browser or file manager you used, open the APK, then revoke that installation permission. Development builds may require uninstalling a build signed with another key. Back up first.
* Select **Add folder** to index your music. Playback and local data work without a cloud account. In Settings you can disable automatic yt-dlp updates and online lyrics. Self-hosted sync is opt-in. Use a private, dedicated location and review [the format](docs/SYNC_FORMAT.md) first.
* Put your own artwork in `src/logo.png` and rebuild for the in-app brand mark. The Shivoham Labs mark belongs in About. Launcher icons are still the Flutter defaults.

## Features

Browse local songs, projects, playlists, artists and albums. Search cached lyrics, favorite tracks, manage a queue, set a sleep timer, adjust speed and EQ, export M3U8 or PLS, and view listening history. **Hassle Free** previews metadata operations. Display changes are the default. Test disk edits on copies first. **Mashup Studio** creates non-destructive recipes and renders audio with FFmpeg.

**YouTube import (via yt-dlp)** previews links, downloads checked items in sequence and maintains a playlist. You are responsible for complying with YouTube’s Terms of Service and applicable copyright laws. Only download content you have the right to download.

## Screenshots

Desktop and Android screenshots pending.

## Credits and licensing

Jugni source is licensed under [GPL-3.0-or-later](LICENSE). This choice accommodates GPL-enabled media builds. The maker's brand assets remain separate. [yt-dlp](https://github.com/yt-dlp/yt-dlp#licensing) uses the Unlicense for its source and distributes third-party components under additional terms. [FFmpeg](https://ffmpeg.org/legal.html) can be LGPL or GPL depending on configuration. [mpv](https://github.com/mpv-player/mpv/blob/master/Copyright) also has build-dependent terms. Thanks to [media_kit](https://github.com/media-kit/media-kit), [youtubedl-android](https://github.com/yausername/youtubedl-android) and [LRCLIB](https://lrclib.net). Retain upstream notices and supply the corresponding source for the actual binaries you distribute. Review the precise build flags, licenses, notices and source availability before public release.
