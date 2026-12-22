part of 'main.dart';

extension _UpdatePanel on _HomeState {
  String get repository {
    final String? saved = db.local['releaseRepo'];
    return saved == null || saved.toLowerCase() == 'shivoham-labs/jugni'
        ? releaseRepo
        : saved;
  }
  String get releases => 'https://github.com/$repository/releases';
  Future<void> checkApp() async {
    appRelease = null;
    try {
      final tag = releaseTag(await latest(repository));
      final newer = newerApp(tag);
      if (newer) appRelease = tag;
      updateResults['Jugni'] = newer
          ? '$tag available · open the release to install'
          : 'Current · latest release $tag';
    } on HttpException catch (e) {
      if (!e.message.contains('404')) rethrow;
      updateResults['Jugni'] = 'No public release found for $repository';
    }
  }

  Future<void> manageTools(List<String> tools, {bool? nightly}) async {
    if (checkingTools || importer.busy || importer.updating) return;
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
    final locked = checkingTools || importer.busy || importer.updating;
    final tools = [
      'yt-dlp',
      if (Platform.isWindows) ...['node', 'ffmpeg'],
      'Jugni',
    ];
    final nightly = db.local['nightly'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
          button(
            appRelease == null ? 'Jugni releases' : 'Get $appRelease',
            Icons.open_in_new,
            () => run(() async {
              final url = Uri.parse(
                appRelease == null ? releases : '$releases/tag/$appRelease',
              );
              if (!await launchUrl(url, mode: LaunchMode.externalApplication))
                throw Exception('Could not open $url');
            }),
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
                    await setting('releaseRepo', value, local: true);
                    appRelease = null;
                    updateResults.remove('Jugni');
                  }),
            child: const Text('Release source'),
          ),
        ]),
        Text(
          Platform.isAndroid
              ? 'Open Releases and install the matching APK signed by the same publisher.'
              : 'Open Releases, extract the Windows ZIP to a new folder, then close Jugni and launch the new copy.',
        ),
      ],
    );
  }
}
