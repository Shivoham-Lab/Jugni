part of 'main.dart';

extension _UpdatePanel on _HomeState {
  String get repository {
    final String? saved = db.local['releaseRepo'];
    return saved == null || saved.toLowerCase() == 'shivoham-labs/jugni'
        ? releaseRepo
        : saved;
  }

  static const installer = MethodChannel('jugni/install');
  DateTime? get lastCheck => DateTime.tryParse(db.local['lastAppCheck'] ?? '');
  Future<void> automaticCheck() async {
    if (appRelease != null ||
        checkingTools ||
        installing ||
        autoChecking ||
        (lastCheck != null &&
            DateTime.now().difference(lastCheck!) < const Duration(hours: 12)))
      return;
    autoChecking = true;
    try {
      await checkApp();
    } catch (e) {
      updateResults['Jugni'] = 'Automatic check failed. Tap Check to retry.';
    } finally {
      autoChecking = false;
      update();
    }
  }

  Future<void> checkApp() async {
    final source = repository;
    try {
      final release = await latest(source);
      if (!mounted || repository != source) return;
      final tag = releaseTag(release);
      final abis = Platform.isAndroid
          ? await installer.invokeListMethod<String>('abis') ?? <String>[]
          : null;
      final next = AppUpdate.select(release, source, abis: abis);
      if (next?.tag != appRelease?.tag) hideUpdate = false;
      appRelease = next;
      updateResults['Jugni'] = next != null
          ? '$tag available'
          : 'Current · latest release $tag';
      if (next == null) {
        await db.patch('local', {
          'lastAppCheck': DateTime.now().toIso8601String(),
        });
        if (Platform.isAndroid) {
          // A successful install replaces our process, so clear its APK on next launch.
          try {
            final apk = File(
              p.join(
                (await getTemporaryDirectory()).path,
                'jugni-updates',
                'jugni.apk',
              ),
            );
            if (await apk.exists()) await apk.delete();
          } on FileSystemException {
            // Android can evict cache files at any time.
          }
        }
      }
    } on HttpException catch (e) {
      if (!e.message.contains('404')) rethrow;
      updateResults['Jugni'] = 'No public release found for $repository';
    }
  }

  Future<void> installApp() async {
    final next = appRelease;
    if (next == null || installing || checkingTools || autoChecking) return;
    installing = true;
    update();
    try {
      final android = Platform.isAndroid;
      if (!await confirm(
        'Install Jugni ${next.tag}?',
        'Source: $repository\n${next.name} · ${(next.size / 1048576).toStringAsFixed(1)} MB\n\n${android ? "Android will ask you to confirm the update." : "Jugni will close and restart. Finish edits first."}',
        'Download & install',
      ))
        return;
      updateResults['Jugni'] = 'Preparing download…';
      updatePercent = 0;
      update();
      final cache = Directory(
        p.join((await getTemporaryDirectory()).path, 'jugni-updates'),
      );
      final file = await next.download(cache, (n) {
        final percent = n * 100 ~/ next.size;
        if (updatePercent == percent) return;
        updatePercent = percent;
        updateResults['Jugni'] = percent == 100
            ? 'Verifying download…'
            : 'Downloading · $percent%';
        update();
      });
      if (!mounted) return;
      if (importer.busy ||
          importer.updating ||
          syncing ||
          connecting ||
          scanning) {
        throw Exception(
          'Finish the current task and tap install again. Your download is saved.',
        );
      }
      if (android) {
        final opened = await installer.invokeMethod<bool>('install');
        updateResults['Jugni'] = opened == true
            ? 'Confirm in Android. Tap install again if cancelled.'
            : 'Allow installs from Jugni, return here and tap install again.';
      } else {
        updateResults['Jugni'] = 'Preparing restart…';
        update();
        await startWindowsUpdate(file);
        exit(0);
      }
    } catch (e) {
      updateResults['Jugni'] = 'Update failed · $e';
      say('$e');
    } finally {
      installing = false;
      updatePercent = null;
      update();
    }
  }

  Future<void> manageTools(List<String> tools, {bool? nightly}) async {
    if (autoChecking ||
        checkingTools ||
        installing ||
        importer.busy ||
        importer.updating)
      return;
    checkingTools = true;
    try {
      for (final tool in tools) {
        updateResults[tool] = 'Checking…';
        update();
        try {
          if (tool == 'Jugni') {
            await checkApp();
          } else if (tool == 'yt-dlp') {
            await importer.update(nightly: nightly);
            updateResults[tool] = 'Ready · ${db.local['version']}';
          } else {
            final version = await updateWindowsTool(db.root, tool);
            if (tool == 'ffmpeg') ffmpegBin = componentDir(db.root, tool);
            await db.patch('local', {'version-$tool': version});
            updateResults[tool] = 'Ready · $version';
          }
        } catch (e) {
          updateResults[tool] = 'Update failed · $e';
        }
        update();
      }
    } finally {
      checkingTools = false;
      update();
    }
  }

  Widget updatePanel() {
    final locked =
        autoChecking ||
        checkingTools ||
        installing ||
        importer.busy ||
        importer.updating;
    final tools = [
      'yt-dlp',
      if (Platform.isWindows) ...['node', 'ffmpeg'],
      'Jugni',
    ];
    final nightly = db.local['nightly'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (appRelease != null) ...[
          FilledButton.icon(
            onPressed: locked || autoChecking ? null : installApp,
            icon: const Icon(Icons.system_update_alt),
            label: Text(
              installing
                  ? 'Installing…'
                  : 'Download & install ${appRelease!.tag}',
            ),
          ),
          if (installing)
            LinearProgressIndicator(
              value: updatePercent == null || updatePercent == 100
                  ? null
                  : updatePercent! / 100,
            ),
          Text(updateResults['Jugni'] ?? ''),
        ],
        toggle(
          'Check for Jugni updates automatically',
          'appUpdates',
          initial: true,
          local: true,
        ),
        Text(
          Platform.isAndroid
              ? 'The Jugni APK includes FFmpeg, QuickJS, Python and the playback engine. Install a new APK to update them.'
              : 'Jugni updates its private copies of Node.js, FFmpeg and FFprobe. The player engine ships with Jugni.',
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: locked ? null : () => manageTools(tools),
          icon: const Icon(Icons.system_update_alt),
          label: Text(
            checkingTools
                ? 'Checking tools…'
                : importer.busy
                ? 'Import in progress'
                : importer.updating
                ? 'Updating yt-dlp…'
                : 'Update tools & check Jugni',
          ),
        ),
        for (final tool in tools)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(switch (tool) {
              'Jugni' => 'Jugni $jugniVersion',
              'node' => 'Node.js · YouTube runtime',
              'ffmpeg' => 'FFmpeg + FFprobe',
              _ => 'yt-dlp · ${nightly ? "Nightly" : "Stable"}',
            }),
            subtitle: Text(
              updateResults[tool] ??
                  (tool == 'Jugni'
                      ? repository
                      : tool == 'yt-dlp'
                      ? db.local['version'] ?? 'Bundled'
                      : db.local['version-$tool'] ?? 'Bundled'),
            ),
            trailing: TextButton(
              onPressed: locked ? null : () => manageTools([tool]),
              child: Text(tool == 'Jugni' ? 'Check' : 'Update'),
            ),
          ),
        wrap([
          OutlinedButton(
            onPressed: locked
                ? null
                : () => run(() async {
                    if (!nightly &&
                        !await confirm(
                          'Use nightly yt-dlp?',
                          'Nightly builds can fix recent site changes but may be less stable. Daily updates will follow this channel.',
                        ))
                      return;
                    await manageTools(['yt-dlp'], nightly: !nightly);
                  }),
            child: Text(nightly ? 'Switch to stable' : 'Try yt-dlp nightly'),
          ),
          TextButton(
            onPressed: locked
                ? null
                : () => run(() async {
                    final result = await form('GitHub releases', {
                      'Trusted owner/repository': repository,
                    });
                    if (result == null) return;
                    final value = result.values.first.toString().trim();
                    if (!RegExp(
                      r'^[A-Za-z0-9_-][\w.-]*/[A-Za-z0-9_-][\w.-]*$',
                    ).hasMatch(value))
                      throw Exception('Enter owner/repository');
                    if (!await confirm(
                      'Trust $value?',
                      'This publisher can supply executable updates. Only select a repository you trust.',
                    ))
                      return;
                    await setting('releaseRepo', value, local: true);
                    await db.patch('local', {'lastAppCheck': null});
                    appRelease = null;
                    updateResults.remove('Jugni');
                  }),
            child: const Text('Release source'),
          ),
        ]),
        Text(
          Platform.isAndroid
              ? 'Jugni verifies the download. Android confirms installation.'
              : 'Jugni verifies the download and restarts to install it.',
        ),
      ],
    );
  }
}
