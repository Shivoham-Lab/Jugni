# Build Jugni

Use stable Flutter (development version 3.50.3), Git and JDK 17 or compatible. Run `flutter doctor -v`, `flutter pub get`, `flutter analyze lib test` and `flutter test` from the checkout. Keep Flutter outside the repository for normal development. A workspace-local SDK can be used in PowerShell with the following commands.

```powershell
$env:Path = "$pwd\.sdk\flutter\bin;$env:Path"
$env:PUB_CACHE = "$pwd\.sdk\pub"
```

## Windows x64

Install Visual Studio 2022 with Desktop development with C++, MSVC, CMake tools and a Windows SDK. Enable developer mode for plugin symlinks. Run the build and bundle steps before testing file scans. The standalone FFmpeg CLI is required in addition to media_kit's libraries.

```powershell
flutter build windows
./tools/bundle.ps1
./build/windows/x64/runner/Release/jugni.exe
```

For debugging, run `flutter build windows --debug`, then `./tools/bundle.ps1 build/windows/x64/runner/Debug` and `flutter run -d windows`. The bundle script retrieves yt-dlp from GitHub, Node.js 24 from nodejs.org and FFmpeg essentials from Gyan. Each download is checked against the publisher's SHA-256 digest. Jugni prefers its app-local component updates over the bundled copies.

### This workstation

The local build used the installed MSVC and Windows SDK with CLion's CMake and Ninja. Visual Studio lacks the CMake and ATL components. The ignored workspace SDK has local compiler discovery paths, and `build/compat/atlstr.h` provides two Windows string conversion helpers for the secure storage plugin. These local changes are unnecessary with a complete Visual Studio installation including ATL. The local fallback uses `./build/native.cmd` after Flutter generates its CMake configuration. To run the muted native smoke test with the local FFmpeg tools and extracted libmpv, use `flutter test --no-pub --dart-define=JUGNI_TEST_BIN=build/bin`.

## Android

Install Android Studio, SDK tools, platform and NDK matching Flutter. Accept the SDK licenses. On this workstation, the NDK is under `.sdk/android-ndk-r28c`. For the project-local Android SDK set both PowerShell variables `$env:ANDROID_HOME` and `$env:ANDROID_SDK_ROOT` to `"$pwd\.sdk\android"`. Connect a device with USB debugging and use `flutter devices` and `flutter run -d DEVICE_ID`. Gradle resolves youtubedl-android and its FFmpeg module from Maven Central. Build with `flutter build apk --release --split-per-abi`. Check build/app/outputs/flutter-apk. Minimum API 24. The generated signing configuration uses a development key. Configure a persistent private release key before publishing updates.

## Release

For the Windows installer, run `ISCC.exe tools/Jugni.iss` with Inno Setup 6 after bundling the Windows release. Distribute `build/Jugni-Setup-x64.exe` alongside the ZIP. The in-app updater still uses the ZIP.

Automatic publication requires a configured Android signing key. Without it, CI produces testing artifacts only. For a locally signed release, upload the verified APKs and Windows ZIP together to a stable GitHub release using a three-part tag such as `v1.0.0`.

The GitHub workflow builds on manual dispatch or tags matching v*. Only tags publish. Match the release tag, the version in pubspec.yaml and jugniVersion in lib/updates.dart. Increment the Android build number for each update. Review notices, signing and media redistribution terms before publishing. Jugni checks the public GitHub latest release endpoint. A private repository or a repository without a published release can return 404.

Use a consistent Android signing identity across releases. For local release builds, set JUGNI_KEYSTORE to the absolute keystore path, plus JUGNI_STORE_PASSWORD, JUGNI_KEY_ALIAS and JUGNI_KEY_PASSWORD. For GitHub Actions, use repository secrets with those three password and alias names plus JUGNI_KEYSTORE_BASE64 containing the encoded keystore. Keep the signing material out of source control. Without a configured keystore the build uses a development key, which can differ between runners. An APK signed by a different key cannot update an existing installation in place.

## Preview scope

* Test on copies. File edits remux through FFmpeg. Some containers cannot store the requested metadata or artwork. Undo keeps the last batch in SQLite with adjacent .bak files for tag edits. Older backups need manual cleanup. No undo guarantee across external edits or interrupted operations.
* Android library folders use persistent read access through the system document picker. Re-select old filesystem folders once with **Add folder**. Jugni scans nested audio and streams document URIs. FFmpeg operations temporarily copy their inputs into the app cache. Display edits stay in Jugni. Document folders do not support writing tags back, project files, or playlist sidecars. Download destinations still use filesystem paths, subject to Android storage restrictions.
* Crossfade uses two players. Zero fade queues the next eligible local track in mpv with gapless audio enabled. Transitions with shuffle, EQ, PCM or cloud preparation may have a gap. The audio-only mpv build lacks the FFmpeg EQ filters, so non-flat EQ renders a cached FLAC on opening a local track. Raw PCM and URLs bypass EQ. Desktop shortcuts are in-window. The Windows runner registers SMTC where available, with playback commands in its tray menu. Enable close-to-tray in Settings. The Android widget, alarm and a separate sleep notification are pending.
* Import pause interrupts the active process. Resume reruns checked entries and skips existing downloads. Retry with the same link. Live site restrictions, metadata embedding, subtitles and some formats depend on the installed tools. Jugni uses bundled Node.js on Windows and QuickJS on Android. It does not extract browser cookies.
* Lyrics use FFmpeg-exposed tags, sidecars and LRCLIB. Binary synced tags and captions are not fully decoded. Mashup preview renders a temporary WAV before playback. Cleanup offers a subset of the requested heuristics and templates. Duplicate handling hides extras. The automatic display recipe is named Auto.
* SQLite records are loaded into memory. Large library performance, background operation, every audio format and provider interoperability require device testing. See SYNC_FORMAT.md for transfer limits. English only. CSV matching, full localization and log export remain pending.
