# Jugni

A local-first Flutter music player for Windows and Android by Shivoham Labs. Development preview. See [build instructions](docs/BUILDING.md) for platform limitations and verification.

## Get started

* **Settings → Updates** checks the latest public release from [Shivoham-Labs/Jugni](https://github.com/Shivoham-Labs/Jugni/releases). You can also open Updates from the import toolbar. **Update tools & check Jugni** updates each independently replaceable component and shows any failures. Installing a Jugni release requires opening the release and choosing the matching ZIP or APK.
* **Windows** bundles Node.js, yt-dlp, FFmpeg and FFprobe. Updates use private copies in Jugni's application support folder. **Android** updates yt-dlp separately. Its QuickJS, Python and FFmpeg components ship in the APK. The playback engine updates with Jugni on both platforms.
* When a media request returns HTTP 403, Jugni requests fresh formats and retries once with another audio stream, without embedding the thumbnail. If access is still denied, verify the video plays on the same network. Update yt-dlp or try the nightly channel, then retry with the same selection. Jugni skips existing successful tracks. Availability and sign-in requirements still apply.
* If an older build saved the file but reported **No readable audio stream**, retry with the same folder, format and selection. Jugni can reuse a complete file when its embedded source URL and duration match. Leave the original file in place during the retry.

* Open **Settings → Keyboard shortcuts** and choose an action. Press a key combination, then save. Shortcuts work while Jugni has focus, including with a hardware keyboard on Android. Each device keeps its bindings. **Reset all** restores the defaults.
* Open **Playlists → Smart playlist** to combine rules. For example, match all of **Favorite → yes** and **Plays → at most → 3**, sort by **Days since added** ascending and set a limit of 25. The preview shows the current match count. **Edit rules** changes the live list. Duplicate or export to keep a snapshot. Sync sends the rules, so devices with different libraries can show different results.

* Windows — extract the complete ZIP from GitHub Releases and launch jugni.exe alongside its DLLs and data directory. Install the x64 Visual C++ redistributable if required.
* Android — choose the APK matching your CPU (usually arm64-v8a). Allow installation from the browser or file manager you used, open the APK, then revoke that installation permission. Development builds may require uninstalling a build signed with another key. Back up first.
* Select **Add folder** to index your music. Playback and local data work without a cloud account. In Settings you can disable automatic yt-dlp updates and online lyrics. Self-hosted sync is opt-in. Use a private, dedicated location and review [the format](docs/SYNC_FORMAT.md) first.
* On Windows, minimize Jugni or select **Mini player** in the sidebar. Use the expand button or Escape to return. Minimize a second time to send the player to the taskbar. Settings controls automatic switching and keeping the mini player on top.
* Windows watches selected folders and subfolders while Jugni runs. It groups rapid changes and checks once a minute for missed events. Removed tracks leave Songs but keep their playlist references. Use **Sort tracks** to order the library, and the speaker button to mute without losing your volume setting.
* **Settings → Jugni Cloud** uses your own Supabase and Cloudinary accounts. Follow the [cloud sync guide](cloud_sync.md) to deploy the database and Edge Function. Keep Cloudinary credentials in your Supabase project. S3 and WebDAV remain available under **Advanced storage**.
* On Android, start a song and switch apps. Allow notifications to use playback controls. Jugni uses a foreground media service.
* On Android, use **Add folder** and select **Use this folder** in the system picker. Jugni automatically updates selected folders and their subfolders when songs are added or removed. It checks again when you return to the app and every 30 seconds while open if a change goes unreported. Folders added before 0.1.2 may need to be selected again once.
* In **Settings → Appearance**, select a theme, then choose **Accent** or **Background**. Drag across the color field and adjust the hue slider, or enter a six-digit hex value. **Reset colors** restores the selected theme. A custom background determines light or dark text until you reset or choose another theme.
* Drag the Windows title bar to move Jugni or double-click it to maximize and restore. The title bar follows the selected colors.
* Choose your starting library view, banner artwork, row spacing and cover style in Settings. The square Jugni logo supplies the app icons. About shows the wide logo and links to [Shivoham Labs](https://shivoham-lab.vercel.app/).

## Features

Browse local songs, projects, playlists, artists and albums. Search cached lyrics, favorite tracks, manage a queue, set a sleep timer, adjust speed and EQ, export M3U8 or PLS, and view listening history. **Hassle Free** previews metadata operations. Display changes are the default. Test disk edits on copies first. **Mashup Studio** creates non-destructive recipes and renders audio with FFmpeg.

**YouTube import (via yt-dlp)** previews links and downloads checked items in order. Use **Select all** or **Deselect all** to change the whole selection. With two or more tracks selected, turn off **Create playlist** to import just the tracks. Each new preview starts with this option on. Jugni saves a playlist and an M3U8 file only when the option is on and at least two distinct tracks are available. You are responsible for complying with YouTube’s Terms of Service and applicable copyright laws. Only download content you have the right to download.

## Screenshots

Desktop and Android screenshots pending.

## Credits and licensing

Jugni source is licensed under [GPL-3.0-or-later](LICENSE). This choice accommodates GPL-enabled media builds. The maker's brand assets remain separate. [yt-dlp](https://github.com/yt-dlp/yt-dlp#licensing) uses the Unlicense for its source and distributes third-party components under additional terms. [FFmpeg](https://ffmpeg.org/legal.html) can be LGPL or GPL depending on configuration. [mpv](https://github.com/mpv-player/mpv/blob/master/Copyright) also has build-dependent terms. Thanks to [media_kit](https://github.com/media-kit/media-kit), [youtubedl-android](https://github.com/yausername/youtubedl-android) and [LRCLIB](https://lrclib.net). Retain upstream notices and supply the corresponding source for the actual binaries you distribute. Review the precise build flags, licenses, notices and source availability before public release.
