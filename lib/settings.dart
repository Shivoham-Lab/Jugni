part of 'main.dart';

extension _Settings on _HomeState {
  Widget choice(String label, String key, List<String> options) => select(
    label,
    options,
    '${prefs[key] ?? options.first}',
    (v) => setting(key, v),
  );
  Widget toggle(
    String text,
    String key, {
    bool initial = false,
    bool local = false,
  }) => SwitchListTile(
    title: Text(text),
    value: (local ? db.local : prefs)[key] ?? initial,
    onChanged: (v) => run(() async {
      if (key == 'sync' && !v && db.local['backgroundSync'] == true)
        await scheduleBackground(false);
      await setting(key, v, local: local);
      if (['tray', 'autoMini', 'pinMini'].contains(key))
        await d.updateWindows();
      if (key == 'gain') await d.filters();
    }),
  );
  Future<void> scheduledSync() async {
    if (!await meetsConditions(db.local)) {
      say('Sync waiting for Wi-Fi or power');
      return;
    }
    await syncNow();
  }

  Future<void> scheduleBackground(bool enabled) async {
    if (Platform.isWindows) {
      final task = 'Jugni-Sync-${identity(db.root).substring(0, 12)}';
      final result = await Process.run(
        p.join(Platform.environment['SystemRoot']!, 'System32', 'schtasks.exe'),
        enabled
            ? [
                '/Create',
                '/TN',
                task,
                '/SC',
                'MINUTE',
                '/MO',
                '30',
                '/IT',
                '/TR',
                '"${Platform.resolvedExecutable}" --scheduled-sync',
                '/F',
              ]
            : ['/Delete', '/TN', task, '/F'],
      );
      if (result.exitCode != 0) throw Exception(result.stderr);
    } else if (await native.invokeMethod<bool>('schedule', enabled) != true) {
      throw Exception('Unable to schedule background sync');
    }
    await setting('backgroundSync', enabled, local: true);
  }

  Future<void> syncNow() async {
    if (syncing || connecting) return;
    final config = await credentials();
    if (config.isEmpty) {
      say('Sign in to Jugni Cloud or connect advanced storage first');
      return;
    }
    if (syncing || connecting) return;
    syncing = true;
    say('Syncing…');
    try {
      await Remote(config).sync(db);
      say('Synced');
      d.refresh();
    } finally {
      syncing = false;
      update();
    }
  }

  Future<void> connectCloud(bool register) async {
    if (syncing || connecting) return;
    connecting = true;
    update();
    try {
      final previous = await credentials();
      final values = await form(
        register ? 'Create Jugni Cloud account' : 'Sign in to Jugni Cloud',
        {
          'Supabase URL': db.local['projectUrl'] ?? '',
          'Publishable key': db.local['projectKey'] ?? '',
          'Email': previous['email'] ?? '',
          'Password': '',
        },
        ok: register ? 'Create account' : 'Sign in',
      );
      if (values == null) return;
      final String url = values['Supabase URL'].trim();
      final String key = values['Publishable key'].trim();
      final session = await cloudAuth(
        url,
        key,
        values['Email'],
        values['Password'],
        register: register,
      );
      await db.patch('local', {
        'projectUrl': projectUrl(url),
        'projectKey': key,
      });
      if (session == null) {
        say('Check your email to confirm your account, then sign in.');
        return;
      }
      final changed =
          previous['Prefix'] != session['Prefix'] ||
          previous['Endpoint'] != session['Endpoint'];
      if (changed &&
          !await confirm(
            'Connect Jugni Cloud?',
            'Sync this device’s playlists, history, favorites and settings with ${session['email']}? Your local library stays on this device. Choose audio folders separately.',
          ))
        return;
      final remote = Remote(session);
      await remote.request('GET', 'library.json');
      await remote.test();
      await saveConnection(session, changed);
    } finally {
      connecting = false;
      update();
    }
    await syncNow();
  }

  Future<void> saveConnection(RowData config, bool changed) async {
    await vault.write(key: 'connection', value: jsonEncode(config));
    connectedProvider = config['type'];
    await db.patch('local', {
      'provider': connectedProvider,
      'sync': true,
      if (changed) ...{'mirror': [], 'lastSync': null},
    });
    say('Connected to $connectedProvider');
  }

  Future<void> setup(String type) async {
    if (connecting || syncing) return;
    final previous = await credentials();
    final saved = previous['type'] == type ? previous : <String, dynamic>{};
    final values = await form('$type · Test connection', {
      'Endpoint': saved['Endpoint'] ?? 'https://',
      if (type == 'S3') ...{
        'Bucket': saved['Bucket'] ?? '',
        'Region': saved['Region'] ?? 'us-east-1',
      },
      passphraseLabel: saved[passphraseLabel] ?? '',
      'Prefix': saved['Prefix'] ?? 'jugni',
      'Username / access key': saved['Username / access key'] ?? '',
      'Password / secret key': saved['Password / secret key'] ?? '',
    }, ok: 'Test connection');
    if (values == null) return;
    values['type'] = type;
    if (connecting || syncing) return;
    connecting = true;
    update();
    try {
      final changed =
          previous.isNotEmpty && Remote(previous).scope != Remote(values).scope;
      if (changed &&
          !await confirm(
            'Switch storage?',
            'Sync this local library with $type instead? Upload selections will reset.',
          ))
        return;
      await Remote(values).test();
      await saveConnection(values, changed);
    } finally {
      connecting = false;
      update();
    }
  }

  Widget settings() => scroll([
    ListTile(
      leading: const Icon(Icons.cloud_outlined),
      title: const Text('Jugni Cloud'),
      subtitle: Text(connectedProvider ?? 'Sign in or choose advanced storage'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => go(12),
    ),
    heading('Library'),
    wrap([
      button('Add folder', Icons.add, () => run(addFolder)),
      button('Statistics', Icons.bar_chart, () => go(10)),
      button('Equalizer', Icons.tune, () => go(9)),
      button('Keyboard shortcuts', Icons.keyboard, () => run(editShortcuts)),
      button('Updates', Icons.system_update_alt, () => go(11)),
    ]),
    for (final dir in folders)
      ListTile(
        title: Text(folderLabel(dir)),
        trailing: icon(
          Icons.remove_circle_outline,
          'Remove folder',
          () => run(() async {
            if (!await confirm(
              'Remove folder?',
              'Remove ${folderLabel(dir)} and its songs from this device’s library? Files stay on disk. Add the folder again to restore them.',
              'Remove',
            ))
              return;
            await db.forgetFolder(dir);
            await watching.remove(dir);
            await refreshAfterRemoval();
            if (dir.startsWith('content://')) {
              await musicFolders.invokeMethod<void>('release', dir);
              if (folders.isNotEmpty) await scan(automatic: true);
            }
            say('Folder removed · Files kept');
          }),
        ),
      ),
    if ((db.local['removedSongs'] as Map?)?.isNotEmpty == true)
      ExpansionTile(
        title: const Text('Removed songs'),
        children: [
          for (final id
              in (db.local['removedSongs'] as Map).keys.cast<String>())
            ListTile(
              title: Text(d.title(id)),
              subtitle: Text(d.artist(id)),
              trailing: TextButton(
                child: const Text('Restore'),
                onPressed: () => run(() async {
                  await setting(
                    'removedSongs',
                    Map<String, dynamic>.from(db.local['removedSongs'])
                      ..remove(id),
                    local: true,
                  );
                  say(
                    db.excluded(id)
                        ? 'Add its folder again to see this track.'
                        : 'Song restored',
                  );
                }),
              ),
            ),
        ],
      ),
    ListTile(
      title: const Text('Download folder'),
      subtitle: Text(download),
      trailing: const Icon(Icons.folder_open),
      onTap: () => run(() async {
        final path = await FilePicker.platform.getDirectoryPath();
        if (path != null) {
          download = path;
          await setting('download', path, local: true);
        }
      }),
    ),
    heading('Appearance'),
    appearance(),
    wrap([
      choice('Artist', 'artist', ['Tag', 'Folder', 'Hidden']),
      choice('Start in', 'startView', [
        'Songs',
        'Albums',
        'Artists',
        'Favorites',
        'Recently added',
        'Recently played',
        'Downloads',
      ]),
      choice('Rows', 'density', ['Comfortable', 'Compact', 'Spacious']),
      choice('Covers', 'corners', ['Rounded', 'Square', 'Circle']),
      choice('Library artwork', 'scene', [
        'Aurora',
        'Theme',
        'Sunset',
        'Ocean',
        'Minimal',
      ]),
    ]),
    toggle('Show library banner', 'banner', initial: true),
    toggle('Show track artwork', 'covers', initial: true),
    heading('Playback'),
    if (Platform.isWindows) ...[
      toggle(
        'Open mini player on minimize',
        'autoMini',
        initial: true,
        local: true,
      ),
      toggle('Keep mini player on top', 'pinMini', initial: true, local: true),
    ],
    if (Platform.isAndroid)
      const ListTile(
        leading: Icon(Icons.headphones),
        title: Text('Background playback'),
        subtitle: Text(
          'Music continues when you switch apps or lock the screen. Use the playback notification to control it.',
        ),
      ),
    toggle('Show filenames', 'filename'),
    toggle('Restore playback', 'resume', initial: true),
    toggle('ReplayGain', 'gain'),
    if (Platform.isWindows) toggle('Close to system tray', 'tray', local: true),
    toggle('Look up lyrics on LRCLIB', 'online', initial: true),
    range(
      'Crossfade',
      prefs['fade'] ?? 0,
      0,
      12,
      (v) => setting('fade', v.round()),
    ),
    heading('YouTube import (via yt-dlp)'),
    toggle('Clean titles', 'clean', initial: true),
    toggle('Playlist subfolders', 'subfolder', initial: true),
    toggle('Also save YouTube captions as .srt if available', 'captions'),
    toggle(
      'Update yt-dlp daily on launch',
      'updates',
      local: true,
      initial: true,
    ),
    wrap([
      choice('Filename', 'template', ['Automatic', 'Artist - Title', 'Title']),
      choice('Fragments', 'fragments', ['2', '1', '4', '8']),
      choice('Retries', 'retries', ['3', '5', '10']),
      button(
        'Rate limit',
        Icons.speed,
        () => run(() async {
          final r = await form('Bandwidth', {
            'Limit (e.g. 1M, blank for none)': prefs['limit'] ?? '',
          });
          if (r != null) await setting('limit', r.values.first);
        }),
      ),
      button(
        db.local['cookies'] == null ? 'Cookies file' : 'Forget cookies',
        Icons.cookie_outlined,
        () => run(() async {
          await setting(
            'cookies',
            db.local['cookies'] != null
                ? null
                : (await FilePicker.platform.pickFiles())?.files.single.path,
            local: true,
          );
        }),
      ),
    ]),
    ListTile(
      leading: const Icon(Icons.system_update_alt),
      title: const Text('Update Jugni and download tools'),
      subtitle: Text('yt-dlp · ${db.local['version'] ?? 'Bundled'}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => go(11),
    ),
    ...backupAndAbout(),
  ]);
  List<Widget> cloudControls() => [
    Text(
      connectedProvider == null
          ? 'Use your own Supabase and Cloudinary accounts. Store Cloudinary credentials in Supabase Edge Function secrets. Enter only your project URL and publishable key here.'
          : 'Connected to $connectedProvider',
    ),
    if (connecting || syncing) const LinearProgressIndicator(),
    if (connectedProvider != jugniCloud)
      ExpansionTile(
        title: const Text('Set up your project'),
        children: const [
          Text(
            '1. Run the Jugni database migration in Supabase.\n2. Add CLOUDINARY_CLOUD_NAME, CLOUDINARY_API_KEY and CLOUDINARY_API_SECRET to Edge Function secrets.\n3. Deploy jugni-media and enable email sign-in. See cloud_sync.md for commands.\n4. Create an account here, confirm your email and sign in on each device.',
          ),
        ],
      ),
    if (connectedProvider != jugniCloud)
      wrap([
        button(
          'Sign in',
          Icons.cloud_outlined,
          () => run(() => connectCloud(false)),
        ),
        button(
          'Create account',
          Icons.person_add_alt,
          () => run(() => connectCloud(true)),
        ),
      ]),
    ExpansionTile(
      title: const Text('Advanced storage'),
      subtitle: const Text('S3 and WebDAV'),
      children: [
        const Text(
          'Use an HTTPS bucket or WebDAV folder. Use the same optional encryption secret on all devices. Changing encryption requires a new prefix.',
        ),
        wrap([
          for (final type in ['S3', 'WebDAV'])
            button(type, Icons.storage, () => run(() => setup(type))),
        ]),
      ],
    ),
    wrap([
      button('Sync now', Icons.sync, () => run(syncNow)),
      button(
        'Clean old uploads',
        Icons.cloud_off,
        () => run(() async {
          final remote = Remote(await credentials());
          final total = remote.pending(db).length;
          if (total == 0) {
            say('No replaced uploads awaiting cleanup');
            return;
          }
          if (!await confirm(
            'Clean old uploads?',
            'Check $total replaced objects and permanently delete unused ones. Pause other devices first. Local files stay intact.',
          ))
            return;
          if (syncing) return;
          syncing = true;
          try {
            say('Removed ${await remote.cleanup(db)} unused objects');
          } finally {
            syncing = false;
          }
        }),
      ),
      button(
        connectedProvider == jugniCloud ? 'Sign out' : 'Disconnect',
        Icons.link_off,
        () => run(() async {
          if (!await confirm(
            'Disconnect storage?',
            'Forget credentials and stop uploads on this device? Local files and cloud data will remain.',
          ))
            return;
          if (syncing) {
            say('Wait for sync to finish');
            return;
          }
          if (db.local['backgroundSync'] == true)
            await scheduleBackground(false);
          if (connecting) return;
          final config = await credentials();
          if (config['type'] == jugniCloud) await signOutCloud(config);
          await db.patch('local', {
            'sync': false,
            'mirror': [],
            'provider': null,
            'lastSync': null,
          });
          await vault.delete(key: 'connection');
          connectedProvider = null;
          say('Disconnected');
        }),
      ),
    ]),
    toggle('Sync at launch and every 30 minutes', 'sync', local: true),
    SwitchListTile(
      title: const Text('Allow scheduled sync after closing Jugni'),
      subtitle: Text(
        Platform.isWindows
            ? 'Uses Windows Task Scheduler while signed in'
            : 'Android may defer background jobs',
      ),
      value: db.local['backgroundSync'] == true,
      onChanged: db.local['sync'] == true || db.local['backgroundSync'] == true
          ? (v) => run(() => scheduleBackground(v))
          : null,
    ),
    Text('Last sync · ${db.local["lastSync"] ?? "Never"}'),
    toggle('Scheduled sync only on Wi-Fi', 'wifi', local: true),
    toggle('Scheduled sync only on external power', 'power', local: true),
    for (final dir in folders)
      CheckboxListTile(
        title: Text('Upload ${folderLabel(dir)}'),
        value: (db.local['mirror'] ?? []).contains(dir),
        onChanged: (v) {
          final list = List<String>.from(db.local['mirror'] ?? []);
          v == true ? list.add(dir) : list.remove(dir);
          setting('mirror', list, local: true);
        },
      ),
    Text(
      'Cloud audio · ${(db.keys("cloud:").fold<int>(0, (n, k) => n + ((db.data[k]!["size"] ?? 0) as int)) / 1048576).toStringAsFixed(1)} MB',
    ),
  ];
  List<Widget> backupAndAbout() => [
    heading('Backup'),
    wrap([
      button(
        'Export data',
        Icons.save_alt,
        () => run(() async {
          final dir = await FilePicker.platform.getDirectoryPath();
          if (dir == null) return;
          final out = File(
            p.join(dir, 'jugni-${DateTime.now().millisecondsSinceEpoch}.json'),
          );
          await out.writeAsString(jsonEncode(db.export(backup: true)));
          say(out.path);
        }),
      ),
      button(
        'Restore',
        Icons.restore,
        () => run(() async {
          final path =
              (await FilePicker.platform.pickFiles())?.files.single.path;
          if (path != null &&
              await confirm(
                'Restore trusted backup?',
                'Overwrites matching records and local paths.',
              ))
            await db.merge(
              jsonDecode(await File(path).readAsString()),
              backup: true,
            );
        }),
      ),
    ]),
    heading('About $appName'),
    const Text('Jugni $jugniVersion'),
    Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          width: 225,
          height: 150,
          child: Transform.scale(
            scale: 1.55,
            child: Image.asset(
              'src/logo.png',
              fit: BoxFit.cover,
              semanticLabel: appName,
            ),
          ),
        ),
      ),
    ),
    ListTile(
      leading: Image.asset('src/shivoham-lab/Logo.png', width: 46),
      title: const Text('Made by Shivoham Labs'),
      subtitle: const Text('FFmpeg · media_kit · LRCLIB · yt-dlp'),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => launchUrl(
        Uri.parse('https://shivoham-lab.vercel.app/'),
        mode: LaunchMode.externalApplication,
      ),
    ),
    ListTile(
      title: const Text('YouTube import (via yt-dlp)'),
      leading: const Icon(Icons.download),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => launchUrl(Uri.parse('https://github.com/yt-dlp/yt-dlp')),
    ),
    const Text(notice),
    button(
      'Open-source licenses',
      Icons.description_outlined,
      () => showLicensePage(context: context, applicationName: appName),
    ),
  ];
  Widget equalizer() {
    final eq = List<num>.from(prefs['eq'] ?? presets['Flat']!);
    void set(String key, dynamic v) => run(() async {
      await setting(key, v);
      await d.preload();
    });
    return scroll([
      const Text(
        'EQ applies when a local track opens. Processing may take a few seconds.',
      ),
      if (d.id != null)
        button(
          'Apply to current song',
          Icons.equalizer,
          () => d.open(
            d.index,
            start: d.engine.state.playing,
            offset: d.position,
          ),
        ),
      wrap([
        select(
          'Preset',
          [...presets.keys, if (prefs['custom'] != null) 'Custom'],
          'Choose',
          (v) => set('eq', presets[v] ?? prefs['custom']),
        ),
        button('Save custom', Icons.save, () => setting('custom', eq)),
      ]),
      for (final k in ['pre', 'bass', 'treble'])
        range(
          k == 'pre' ? 'Preamp' : k,
          prefs[k] ?? 0,
          -12,
          12,
          (v) => set(k, v),
        ),
      for (var i = 0; i < bands.length; i++)
        range('${bands[i]} Hz', eq[i], -12, 12, (v) {
          eq[i] = v;
          set('eq', eq);
        }),
    ]);
  }

  Future<void> cacheWords(String id) async {
    if (db.data['words:$id'] != null) return;
    final text = await lyrics(d.song(id), prefs['online'] != false);
    if (text.isNotEmpty) await db.put('words:$id', {'text': text});
  }

  Future<void> loadLyrics() async {
    final id = d.id;
    if (id == null) return;
    lyricsKey = id;
    lastLine = -1;
    await cacheWords(id);
  }

  Widget words() {
    final id = d.id;
    if (id == null) return const Text('Choose a song');
    if (lyricsKey != id)
      WidgetsBinding.instance.addPostFrameCallback((_) => run(loadLyrics));
    final String text = db.data['words:$id']?['text'] ?? '';
    final lines = text.split('\n');
    final regex = RegExp(r'^\[(\d+):([\d.]+)\]');
    final times = lines.map((s) {
      final m = regex.firstMatch(s);
      return m == null
          ? null
          : int.parse(m[1]!) * 60 + (double.tryParse(m[2]!) ?? 0);
    }).toList();
    final current = times.lastIndexWhere((t) => t != null && t <= d.position);
    if (current >= 0 && current != lastLine) {
      lastLine = current;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (lyricScroll.hasClients)
          lyricScroll.animateTo(
            (current * 66 - 120)
                .clamp(0, lyricScroll.position.maxScrollExtent)
                .toDouble(),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
      });
    }
    return Column(
      children: [
        wrap([
          button(
            'Edit',
            Icons.edit,
            () => run(() async {
              final r = await form('Lyrics', {'Lyrics': text}, lines: 10);
              if (r != null) await db.put('words:$id', {'text': r['Lyrics']});
            }),
          ),
          button(
            'Save LRC',
            Icons.save,
            () => run(() async {
              final file = File(p.setExtension(d.song(id)['path'], '.lrc'));
              if (!await file.exists() ||
                  await confirm('Overwrite?', file.path))
                await file.writeAsString(text);
            }),
          ),
          button(
            'Embed',
            Icons.album,
            () => run(() async {
              if (await confirm('Write lyrics to file?', text))
                await applyChanges(db, {
                  id: {'lyrics': text},
                }, true);
            }),
          ),
        ]),
        if (text.isEmpty) heading('No lyrics yet'),
        Expanded(
          child: ListView.builder(
            controller: lyricScroll,
            itemCount: lines.length,
            itemExtent: current < 0 ? null : 66,
            itemBuilder: (_, i) => ListTile(
              selected: current == i,
              title: Text(
                lines[i].replaceFirst(regex, ''),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: i == current
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
              onTap: times[i] == null
                  ? null
                  : () => d.seek(
                      Duration(milliseconds: (times[i]! * 1000).round()),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
