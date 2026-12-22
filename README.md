```
╔═══════════════════════════════════════════════════════════════════════╗
║                                                                       ║
║    ███████╗██╗  ██╗██╗██╗   ██╗ ██████╗ ██╗  ██╗ █████╗ ███╗   ███╗   ║
║    ██╔════╝██║  ██║██║██║   ██║██╔═══██╗██║  ██║██╔══██╗████╗ ████║   ║
║    ███████╗███████║██║██║   ██║██║   ██║███████║███████║██╔████╔██║   ║
║    ╚════██║██╔══██║██║╚██╗ ██╔╝██║   ██║██╔══██║██╔══██║██║╚██╔╝██║   ║
║    ███████║██║  ██║██║ ╚████╔╝ ╚██████╔╝██║  ██║██║  ██║██║ ╚═╝ ██║   ║
║    ╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝   ╚═════╝ ╚═╝  ╚═╝╚═╝  ╚═╝╚═╝     ╚═╝   ║
║                                                                       ║
║                 L  A  B  S  ·  शिवोऽहम्  ·  Independent               ║
║                                                                       ║
╚═══════════════════════════════════════════════════════════════════════╝
```
<div align="center">

**Building at the edge of AI, systems, and real-world problems.**

*Shivoham (शिवोऽहम्) — "I am that." Sanskrit. Identity. Intent. Purpose.*

[![Website](https://img.shields.io/badge/website-shivoham--lab.github.io-e8a045?style=flat-square&logo=github)](https://shivoham-lab.github.io)
[![LinkedIn](https://img.shields.io/badge/linkedin-Shivoham_Labs-0A66C2?style=flat-square&logo=linkedin)](https://linkedin.com/company/shivoham-labs)
[![GitHub Org](https://img.shields.io/badge/github-Shivoham--Lab-181717?style=flat-square&logo=github)](https://github.com/Shivoham-Lab)

</div>

---

<div align="center">
<img src="src/logo.png" width="104" alt="Jugni">

# Jugni

**A local music player for Windows and Android by [Shivoham Labs](https://shivoham-lab.vercel.app/)**

[Download](https://github.com/Shivoham-Lab/Jugni/releases/latest) · [Hero features](#hero-features) · [Cloud setup](cloud_sync.md) · [Build from source](docs/BUILDING.md)

</div>

Choose a music folder and press play. Jugni follows changes to your files, builds playlists from listening habits and lets you trim and layer tracks without changing the originals. Your library works offline without an account.

![Jugni on Windows with the collection sidebar, library filters and playback controls](docs/screenshots/windows.png)

## Index

| Start here | Explore Jugni | Reference |
| --- | --- | --- |
| [01 · Installation](#installation) | [04 · Library and playback](#library-and-playback) | [08 · Updates](#updates) |
| [02 · Hero features](#hero-features) | [05 · Playlists and import](#playlists-and-import) | [09 · Troubleshooting](#troubleshooting) |
| [03 · Screenshots](#screenshots) | [06 · Personalization](#personalization) | [10 · Project history](#project-history) |
| [Build guide](docs/BUILDING.md) | [07 · Jugni Cloud](#jugni-cloud) | [11 · Credits and licensing](#credits-and-licensing) |

## Installation

**Already on 1.0.1?** Open **Settings → Updates → Check → Download & install**. Windows updates your existing folder using the portable ZIP. To switch to a Start menu installation, quit the portable copy and run the installer instead. Android keeps your library when you update a release-signed installation.

| Device | Package |
| --- | --- |
| Windows x64 installer | [Jugni-Setup-x64.exe](https://github.com/Shivoham-Lab/Jugni/releases/latest/download/Jugni-Setup-x64.exe) (from 1.0.2) |
| Windows x64 portable | [Jugni-windows-x64.zip](https://github.com/Shivoham-Lab/Jugni/releases/latest/download/Jugni-windows-x64.zip) |
| Most Android phones | [app-arm64-v8a-release.apk](https://github.com/Shivoham-Lab/Jugni/releases/latest/download/app-arm64-v8a-release.apk) |
| Older 32-bit ARM phones | [app-armeabi-v7a-release.apk](https://github.com/Shivoham-Lab/Jugni/releases/latest/download/app-armeabi-v7a-release.apk) |
| Android x86_64 emulator | [app-x86_64-release.apk](https://github.com/Shivoham-Lab/Jugni/releases/latest/download/app-x86_64-release.apk) |

* Windows — run the installer for a per-user installation with optional Start menu and desktop shortcuts. Quit older portable copies from the tray first. Launching Jugni again brings back the existing window. For portable use, extract the complete ZIP and keep jugni.exe alongside its DLLs and data directory. Install the x64 Visual C++ redistributable if required.
* Android — choose the APK matching your CPU (usually arm64-v8a). Allow installation from the browser or file manager you used, open the APK, then revoke that installation permission. Development builds may require uninstalling a build signed with another key. Back up first.
* Select **Add folder** to index your music. Playback and local data work without a cloud account. In Settings you can disable automatic yt-dlp updates and online lyrics. Self-hosted sync is opt-in. Use a private, dedicated location and review [the format](docs/SYNC_FORMAT.md) first.

## Hero features

**Smart playlists that keep changing.** Make a list of favorites you’ve played at most three times. As you listen, familiar songs drop out and new favorites qualify. Preview the count before saving or export a snapshot to keep today’s selection.

**Hassle Free.** Preview changes to messy titles and metadata across a collection. Display edits live in Jugni by default. Back up your originals before applying changes to disk, since FFmpeg can rewrite the media container and some formats cannot store every tag.

**Mashup Studio.** Pick two recordings, trim each part and choose between a sequence and overlapping layers. Listen to the preview, save the recipe for later or export a separate audio file. Your source recordings stay intact.

**A library that follows your folders.** Add a new album from another app and watch it appear in Jugni. The Windows mini player keeps playback controls close while you work. Android keeps playing when you switch apps.

**Your own cloud.** Sync playlists and listening history between devices. Choose which folders may upload audio, then make individual tracks available offline. You control the provider accounts.

## Screenshots

The Windows library is shown above. These screens are from Jugni 1.0.1 running on Android 14.

| Equalizer | Jugni Cloud | In-app updates |
| :---: | :---: | :---: |
| ![Equalizer bands](docs/screenshots/equalizer.png) | ![Cloud account and scheduling options](docs/screenshots/cloud.png) | ![Update settings and tool versions](docs/screenshots/updates.png) |

## Library and playback

Choose **⋮ → Remove from library** on a song to hide it on this device, including after rescans. Use **Settings → Removed songs → Restore** to bring it back. Removing a folder in Settings also removes its songs from view unless another selected folder covers them. Add the folder again to restore it. Neither action deletes files or changes playlists on other devices.

Browse by album, artist, genre or folder. Search titles and cached lyrics, queue tracks, shuffle, change playback speed, set a sleep timer or check listening statistics. Equalizer processing for local files can take a moment when a track opens.

* On Windows, minimize Jugni or select **Mini player** in the sidebar. Use the expand button or Escape to return. Minimize a second time to send the player to the taskbar. Settings controls automatic switching and keeping the mini player on top.
* Windows watches selected folders and subfolders while Jugni runs. It groups rapid changes and checks once a minute for missed events. Removed tracks leave Songs but keep their playlist references. Use **Sort tracks** to order the library, and the speaker button to mute without losing your volume setting.
* On Android, start a song and switch apps. Allow notifications to use playback controls. Jugni uses a foreground media service.
* On Android, use **Add folder** and select **Use this folder** in the system picker. Jugni automatically updates selected folders and their subfolders when songs are added or removed. It checks again when you return to the app and every 30 seconds while open if a change goes unreported. Folders added before 0.1.2 may need to be selected again once.

## Playlists and import

* Open **Playlists → Smart playlist** to combine rules. For example, match all of **Favorite → yes** and **Plays → at most → 3**, sort by **Days since added** ascending and set a limit of 25. The preview shows the current match count. **Edit rules** changes the live list. Duplicate or export to keep a snapshot. Sync sends the rules, so devices with different libraries can show different results.

**YouTube import (via yt-dlp)** previews links and downloads checked items in order. Use **Select all** or **Deselect all** to change the whole selection. With two or more tracks selected, turn off **Create playlist** to import just the tracks. Each new preview starts with this option on. Jugni saves a playlist and an M3U8 file only when the option is on and at least two distinct tracks are available. You are responsible for complying with YouTube’s Terms of Service and applicable copyright laws. Only download content you have the right to download.

## Personalization

* In **Settings → Appearance**, select a theme, then choose **Accent** or **Background**. Drag across the color field and adjust the hue slider, or enter a six-digit hex value. **Reset colors** restores the selected theme. A custom background determines light or dark text until you reset or choose another theme.
* Drag the Windows title bar to move Jugni or double-click it to maximize and restore. The title bar follows the selected colors.
* Choose your starting library view, banner artwork, row spacing and cover style in Settings. The square Jugni logo supplies the app icons. About shows the wide logo and links to [Shivoham Labs](https://shivoham-lab.vercel.app/).
* Open **Settings → Keyboard shortcuts** and choose an action. Press a key combination, then save. Shortcuts work while Jugni has focus, including with a hardware keyboard on Android. Each device keeps its bindings. **Reset all** restores the defaults.

## Jugni Cloud

* **Settings → Jugni Cloud** uses your own Supabase and Cloudinary accounts. Follow the [cloud sync guide](cloud_sync.md) to deploy the database and Edge Function. Keep Cloudinary credentials in your Supabase project. S3 and WebDAV remain available under **Advanced storage**.

Library sync and music uploads are separate. Check **Upload** beside a folder to include its audio. Test a small playlist first. A playlist can arrive before its tracks are playable. See the [sync format](docs/SYNC_FORMAT.md) for identity, conflict handling and provider differences.

## Updates

* **Settings → Updates** checks the latest public release from [Shivoham-Lab/Jugni](https://github.com/Shivoham-Lab/Jugni/releases). You can also open Updates from the import toolbar. **Update tools & check Jugni** updates each independently replaceable component and shows any failures. Starting with 1.0.1, Jugni checks automatically at launch and periodically while open. You can disable checks under Updates. Select **Download & install** to fetch the matching package and verify its SHA-256 against GitHub. Windows needs a writable installation folder and restarts automatically. On Android, allow installs from Jugni if prompted, return to Updates and select install again to use the cached APK. Confirm the Android installation. If you use 1.0.0, install the latest version manually once.
* **Windows** bundles Node.js, yt-dlp, FFmpeg and FFprobe. Updates use private copies in Jugni's application support folder. **Android** updates yt-dlp separately. Its QuickJS, Python and FFmpeg components ship in the APK. The playback engine updates with Jugni on both platforms.

## Troubleshooting

* When a media request returns HTTP 403, Jugni requests fresh formats and retries once with another audio stream, without embedding the thumbnail. If access is still denied, verify the video plays on the same network. Update yt-dlp or try the nightly channel, then retry with the same selection. Jugni skips existing successful tracks. Availability and sign-in requirements still apply.
* If an older build saved the file but reported **No readable audio stream**, retry with the same folder, format and selection. Jugni can reuse a complete file when its embedded source URL and duration match. Leave the original file in place during the retry.
* **An update failed verification.** Retry **Settings → Updates → Check**. Confirm that the trusted release source is `Shivoham-Lab/Jugni`. Jugni refuses incomplete or mismatched downloads.
* **Windows could not replace files.** Close other copies and use a writable installation folder. Keep the executable, update helper, libraries and data directory together.
* **Android rejects an update.** Verify the package architecture and signing identity. Back up before removing a development build. Release-signed builds can update in place.

## Project history

The versioned commits describe development milestones. Published packages start at [v1.0.0](https://github.com/Shivoham-Lab/Jugni/releases/tag/v1.0.0).

| Milestone | What changed |
| --- | --- |
| v0.1–v0.3 | Flutter foundation, library, playback and Android audio |
| v0.4–v0.6 | Windows controls, mini player, themes and import selection |
| v0.7–v0.9 | Folder monitoring, smart playlists and Jugni Cloud |
| v1.0 | First release |
| v1.0.1 | In-app updates |
| v1.0.2 | Windows installer, single-instance launch and reversible library removal |

[Back to index](#index)

## Credits and licensing

Jugni source is licensed under [GPL-3.0-or-later](LICENSE). This choice accommodates GPL-enabled media builds. The maker's brand assets remain separate. [yt-dlp](https://github.com/yt-dlp/yt-dlp#licensing) uses the Unlicense for its source and distributes third-party components under additional terms. [FFmpeg](https://ffmpeg.org/legal.html) can be LGPL or GPL depending on configuration. [mpv](https://github.com/mpv-player/mpv/blob/master/Copyright) also has build-dependent terms. Thanks to [media_kit](https://github.com/media-kit/media-kit), [youtubedl-android](https://github.com/yausername/youtubedl-android) and [LRCLIB](https://lrclib.net). Retain upstream notices and supply the corresponding source for the actual binaries you distribute. Review the precise build flags, licenses, notices and source availability before public release.
