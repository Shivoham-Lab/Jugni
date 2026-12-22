part of 'main.dart';

extension _Library on _HomeState {
  List<String> get songs =>
      {
        ...db.keys('song:'),
        ...db.keys('cloud:').map((k) => k.substring(6)),
      }.where((id) {
        if (db.excluded(id)) return false;
        final s = d.song(id);
        return s['missing'] != true &&
            s['hidden'] != true &&
            s['project'] != true &&
            s['error'] == null;
      }).toList();
  Future<void> addFolder() async {
    final dir = Platform.isAndroid
        ? await musicFolders.invokeMethod<String>('pick')
        : await FilePicker.platform.getDirectoryPath();
    if (dir == null) return;
    final updated = {...folders, dir};
    if (Platform.isAndroid) {
      final doc = Uri.parse(dir).pathSegments.last;
      if (doc.startsWith('primary:'))
        updated.remove('/storage/emulated/0/${folderLabel(dir)}');
      view = 'Songs';
      group = query = '';
      search.clear();
    }
    await db.patch('local', {
      'folders': updated.toList(),
      'removedFolders': List<String>.from(db.local['removedFolders'] ?? [])
        ..remove(dir),
    });
    d.refresh();
    await scan();
  }

  Future<void> refreshAfterRemoval() async {
    selected.removeWhere(db.excluded);
    clips.removeWhere((clip) => db.excluded(clip['id']));
    await d.pruneRemoved();
    d.refresh();
  }

  Future<void> removeSong(String id) async {
    if (!await confirm(
      'Remove from library?',
      'Hide “${d.title(id)}” on this device, including in playlists and the queue. The file stays on disk. Restore it in Settings → Removed songs.',
      'Remove',
    ))
      return;
    await db.patch('local', {
      'removedSongs': {...?db.local['removedSongs'] as Map?, id: true},
    });
    await refreshAfterRemoval();
    say('Removed from library · File kept');
  }

  Future<void> scan({bool automatic = false}) async {
    if (scanning) {
      // Coalesce events during a scan. Explicit rescans keep their feedback.
      pendingAutoScan = (pendingAutoScan ?? true) && automatic;
      return;
    }
    scanning = true;
    final warnings = <String>[];
    void progress(String text) {
      if (!automatic) say(text);
    }

    try {
      for (final dir in folders) {
        if (!mounted || !folders.contains(dir)) continue;
        if (Platform.isAndroid) {
          try {
            if (dir.startsWith('content://')) {
              if (await scanTree(
                    dir,
                    db,
                    progress,
                    active: () => mounted && folders.contains(dir),
                  ) ==
                  0)
                warnings.add('No audio found in ${folderLabel(dir)}.');
            } else {
              await scanFolder(dir, db, progress);
              if (!songs.any(
                (id) => p.isWithin(dir, d.song(id)['path'] ?? ''),
              )) {
                warnings.add(
                  'Choose $dir again with Add folder to refresh access.',
                );
              }
            }
          } catch (_) {
            warnings.add(
              'Could not read ${folderLabel(dir)}. Use Add folder to grant access again.',
            );
          }
          continue;
        }
        try {
          if (Platform.isWindows) watching.watch(dir);
          await scanFolder(dir, db, progress);
        } on FileSystemException {
          warnings.add('Folder unavailable: $dir');
        }
      }
      if (!automatic || message == scanReport) {
        final report = [
          '${songs.length} tracks indexed',
          ...warnings,
        ].join(' · ');
        scanReport = report;
        say(report);
      }
    } finally {
      scanning = false;
      update();
      final pending = pendingAutoScan;
      pendingAutoScan = null;
      if (pending != null && mounted) {
        await scan(automatic: pending);
      }
    }
  }

  Future<bool> prepare(String id) async {
    if (Platform.isAndroid && db.local['askedPlayback'] != true) {
      await Permission.notification.request();
      await db.patch('local', {'askedPlayback': true});
    }
    if (db.data[id] == null && db.data['cloud:$id'] != null)
      await Remote(await credentials()).offline(db, id);
    final song = d.song(id);
    if (ext(song['path'] ?? '') == 'pcm' && db.data['pcm:$id'] == null) {
      final answer = await form('Raw PCM', {
        'Sample rate': '44100',
        'Bits': '16',
        'Channels': '2',
        'Endian (le/be)': 'le',
      });
      if (answer == null) return false;
      await db.put('pcm:$id', {
        'rate': answer['Sample rate'],
        'channels': answer['Channels'],
        'format': 's${answer["Bits"]}${answer["Endian (le/be)"]}',
      });
    }
    return true;
  }

  Widget art(String id, double size) {
    final cover = d.song(id)['cover'];
    final color = Color(colors[id.hashCode % colors.length]);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, Colors.black, .65)!],
        ),
      ),
      child: Icon(Icons.album_outlined, color: Colors.white70, size: size * .6),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(switch (prefs["corners"]) {
        "Circle" => size / 2,
        "Square" => 0.0,
        _ => size / 6,
      }),
      child: cover == null
          ? fallback
          : Image.file(
              File(cover),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: size.round() * 2,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }

  Widget favorite(String id) {
    final key = 'like:$id', liked = db.data[key] != null;
    return icon(
      liked ? Icons.favorite : Icons.favorite_border,
      'Favorite',
      () => run(() => db.put(key, liked ? null : {'liked': true})),
      active: liked,
    );
  }

  Map<String, int> counts() {
    final result = <String, int>{};
    for (final k in db.keys('play:')) {
      final String id = db.data[k]!['id'];
      result[id] = (result[id] ?? 0) + 1;
    }
    return result;
  }

  Widget library() {
    final showBanner =
        view == 'Songs' &&
        query.isEmpty &&
        prefs['banner'] != false &&
        !(Platform.isAndroid && d.id != null && !wide) &&
        MediaQuery.sizeOf(context).height > 660 &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    final grouped = {
      'Albums': 'album',
      'Artists': 'artist',
      'Genres': 'genre',
      'Folders': 'path',
    };
    final key = grouped[view];
    var ids = songs;
    if (view == 'Projects' || view == 'Problem files')
      ids = db
          .keys('song:')
          .where((id) => !db.excluded(id))
          .where(
            (i) => view == 'Projects'
                ? d.song(i)['project'] == true
                : d.song(i)['error'] != null ||
                      d.song(i)['missing'] == true ||
                      [
                        'title',
                        'artist',
                        'album',
                      ].any((f) => d.song(i)[f] == null),
          )
          .toList();
    if (view == 'Favorites')
      ids.retainWhere((i) => db.data.containsKey('like:$i'));
    if (view == 'Downloads')
      ids.retainWhere((i) => d.song(i)['downloaded'] == true);
    if (view == 'Recently added') {
      ids.sort(
        (a, b) => (d.song(b)['added'] ?? 0).compareTo(d.song(a)['added'] ?? 0),
      );
    }
    if (view == 'Recently played') {
      final available = ids.toSet();
      ids = (db.keys('play:').toList()..sort()).reversed
          .map((k) => db.data[k]!['id'] as String)
          .where(available.contains)
          .toSet()
          .toList();
    }
    if (view == 'Most played' || view == 'Never played') {
      final c = counts();
      ids.retainWhere((id) => c.containsKey(id) == (view == 'Most played'));
      ids.sort((a, b) => (c[b] ?? 0).compareTo(c[a] ?? 0));
    }
    if (query.isNotEmpty)
      ids.retainWhere((i) {
        final s = d.song(i);
        return [
          s['title'],
          s['artist'],
          s['album'],
          s['display'] ?? s['path'],
          s['lyrics'],
          db.data['words:$i']?['text'],
        ].join(' ').toLowerCase().contains(query.toLowerCase());
      });
    String category(String id) => key == 'path'
        ? p.dirname(d.song(id)['display'] ?? d.song(id)['path'])
        : d.song(id)[key] ?? 'Unknown';
    final groups = key == null
        ? <String>[]
        : (ids.map(category).toSet().toList()..sort());
    if (key != null && group.isNotEmpty)
      ids.retainWhere((id) => category(id) == group);
    final sortable = ![
      'Recently added',
      'Recently played',
      'Most played',
    ].contains(view);
    final order = prefs['libraryOrder'] ?? 'Default';
    if (sortable && order != 'Default') {
      final values = <String, Comparable>{
        for (final id in ids)
          id: switch (order) {
            'Artist' => d.artist(id).toLowerCase(),
            'Album' => (d.song(id)['album'] ?? '').toString().toLowerCase(),
            'Duration' => d.song(id)['length'] ?? 0,
            'Newest' => -(d.song(id)['added'] ?? 0),
            _ => d.title(id).toLowerCase(),
          },
      };
      ids.sort((a, b) {
        final cmp = values[a]!.compareTo(values[b]);
        return cmp == 0 ? d.title(a).compareTo(d.title(b)) : cmp;
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: search,
          focusNode: focus,
          onChanged: (v) {
            query = v;
            update();
          },
          decoration: InputDecoration(
            hintText: 'Search songs, artists, albums or lyrics',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            fillColor: cs.surfaceContainer,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide.none,
            ),
            suffixIcon: query.isEmpty
                ? null
                : icon(Icons.close, 'Clear', () {
                    search.clear();
                    query = '';
                    update();
                  }),
          ),
        ),
        SizedBox(
          height: 64,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final v in [
                'Songs',
                ...grouped.keys,
                'Favorites',
                'Recently added',
                'Most played',
                'Recently played',
                'Never played',
                'Downloads',
                'Projects',
                'Problem files',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(v),
                    selected: view == v,
                    showCheckmark: false,
                    onSelected: (_) {
                      view = v;
                      group = '';
                      update();
                    },
                  ),
                ),
            ],
          ),
        ),
        if (group.isNotEmpty)
          ActionChip(
            label: Text(group),
            avatar: const Icon(Icons.arrow_back),
            onPressed: () {
              group = '';
              update();
            },
          ),
        if (key != null && group.isEmpty && groups.isNotEmpty)
          Expanded(
            child: ListView.builder(
              itemCount: groups.length,
              itemBuilder: (_, i) => ListTile(
                leading: Icon(icons[0]),
                title: Text(groups[i]),
                onTap: () {
                  group = groups[i];
                  update();
                },
              ),
            ),
          )
        else if (ids.isEmpty)
          Expanded(
            child: ListView(
              children: [
                if ((folders.isEmpty || Platform.isAndroid) &&
                    query.isEmpty &&
                    view == 'Songs') ...[
                  libraryBanner(ids),
                  heading('Start exploring'),
                  shortcuts(),
                ] else ...[
                  heading('No matches'),
                  const Text('Try another view or a different search.'),
                ],
              ],
            ),
          )
        else ...[
          if (showBanner) libraryBanner(ids),
          Row(
            children: [
              Expanded(child: Text('${ids.length} items')),
              if (!showBanner && view != 'Projects' && view != 'Problem files')
                button('Play all', Icons.play_arrow, () => d.load(ids)),
              if (sortable)
                PopupMenuButton<String>(
                  tooltip: 'Sort tracks',
                  icon: const Icon(Icons.sort),
                  onSelected: (value) => setting('libraryOrder', value),
                  itemBuilder: (_) => [
                    for (final value in [
                      'Default',
                      'Title',
                      'Artist',
                      'Album',
                      'Duration',
                      'Newest',
                    ])
                      CheckedPopupMenuItem(
                        value: value,
                        checked: order == value,
                        child: Text(value),
                      ),
                  ],
                ),
              icon(
                Icons.text_fields,
                'Show filenames',
                () => setting('filename', prefs['filename'] != true),
                active: prefs['filename'] == true,
              ),
            ],
          ),
          Expanded(child: trackList(ids)),
        ],
      ],
    );
  }

  Widget trackList(List<String> ids) => ListView.builder(
    itemCount: ids.length,
    itemBuilder: (_, i) {
      final id = ids[i], s = d.song(id);
      final project = s['project'] == true,
          cloud = db.data[id] == null && db.data['cloud:$id'] != null,
          missing =
              s['missing'] == true || s['path'] == null || s['error'] != null;
      final path = s['path'] ?? '';
      final render = project
          ? songs
                .where(
                  (k) =>
                      p.withoutExtension(d.song(k)['path']) ==
                          p.withoutExtension(path) &&
                      ['wav', 'mp3'].contains(ext(d.song(k)['path'])),
                )
                .firstOrNull
          : null;
      return ListTile(
        selected: id == d.id,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        dense: prefs['density'] == 'Compact',
        minVerticalPadding: prefs['density'] == 'Spacious' ? 16 : 6,
        leading: prefs['covers'] == false
            ? null
            : art(id, prefs['density'] == 'Compact' ? 34 : 46),
        title: Text(d.title(id), maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          project
              ? '${s["size"]} bytes · ${DateTime.fromMillisecondsSinceEpoch(s["modified"])}'
              : missing
              ? s['error'] ?? 'Missing · $path'
              : '${d.artist(id)}   ·   ${s["album"] ?? ext(path).toUpperCase()}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => run(() async {
          if (project) {
            if (!await launchUrl(Uri.file(path)))
              throw Exception('No app associated');
          } else if (missing) {
            await scan();
          } else {
            await d.load(ids, i);
          }
        }),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (render != null)
              icon(Icons.play_arrow, 'Play render', () => d.load([render])),
            if (cloud)
              icon(
                Icons.cloud_download_outlined,
                'Make available offline',
                () => run(() async {
                  await prepare(id);
                }),
              ),
            if (!project) ...[
              if (wide) Text(time(s['length'] ?? 0)),
              favorite(id),
              PopupMenuButton<String>(
                onSelected: (v) => run(() async {
                  if (v == 'Remove from library') await removeSong(id);
                  if (v == 'Edit tags') {
                    await editTags(id);
                  }
                  if (v == 'Play next' || v == 'Add to queue') {
                    d.ids.insert(
                      v == 'Play next'
                          ? min(d.ids.length, d.index + 1)
                          : d.ids.length,
                      id,
                    );
                    await d.save();
                    say('Queued');
                  }
                  if (v == 'Add to playlist')
                    await saveList([id], append: true);
                  if (v == 'Hassle Free') {
                    selected
                      ..clear()
                      ..add(id);
                    go(3);
                  }
                  if (v == 'Mashup Studio') {
                    addClip(id);
                    go(4);
                  }
                  if (v == 'Remove download' &&
                      await confirm(v, 'Remove this cached copy?')) {
                    if (!db
                        .keys('song:')
                        .any(
                          (other) =>
                              other != id && db.data[other]?['path'] == path,
                        ))
                      await File(path).delete();
                    await db.put(id, null);
                  }
                }),
                itemBuilder: (_) => [
                  for (final v in [
                    'Play next',
                    'Add to queue',
                    'Add to playlist',
                    'Edit tags',
                    'Hassle Free',
                    'Mashup Studio',
                    if (s['offline'] == true) 'Remove download',
                    'Remove from library',
                  ])
                    PopupMenuItem(value: v, child: Text(v)),
                ],
              ),
            ],
          ],
        ),
      );
    },
  );
  Future<void> saveList(List<String> ids, {bool append = false}) async {
    final name = await ask(
      append ? 'Add to new or existing playlist' : 'Save playlist',
    );
    if (name == null) return;
    final k = 'list:$name';
    if (!append &&
        db.data[k] != null &&
        !await confirm('Replace playlist?', name))
      return;
    await db.put(k, {
      'ids': [if (append) ...db.list(k), ...ids],
    });
    say('Saved $name');
  }

  Widget playlists() {
    final lists = [...db.keys('list:'), ...db.keys('smart:')]
      ..sort(
        (a, b) =>
            (db.data[b]!['pin'] == true ? 1 : 0) -
            (db.data[a]!['pin'] == true ? 1 : 0),
      );
    final smart = activeList.startsWith('smart:');
    final name = activeList.split(':').skip(1).join(':');
    final ids = smart && db.data[activeList] != null
        ? smartIds(db.data[activeList]!)
        : db.visibleList(activeList);
    if (activeList.isNotEmpty) {
      return Column(
        children: [
          wrap([
            icon(Icons.arrow_back, 'All playlists', () {
              activeList = '';
              update();
            }),
            Text(name),
            if (smart)
              button(
                'Edit rules',
                Icons.tune,
                () => run(() => editSmart(activeList)),
              ),
            button('Play', Icons.play_arrow, () => d.load(ids)),
            select(
              'Options',
              [
                'Duplicate',
                'Merge',
                if (!smart) 'Sort',
                if (!smart) 'Shuffle-save',
                'Pin',
                'M3U8',
                'PLS',
                'Text',
                if (db.data[activeList]?['url'] != null) 'Sync playlist',
                'Delete',
              ],
              'Choose',
              (v) => run(() async {
                if (v == 'Duplicate' || v == 'Merge') {
                  await saveList(ids, append: v == 'Merge');
                }
                if (v == 'Sort' || v == 'Shuffle-save') {
                  if (v == 'Sort') {
                    ids.sort((a, b) => d.title(a).compareTo(d.title(b)));
                  } else {
                    ids.shuffle();
                  }
                  final ordered = ids.iterator;
                  await db.patch(activeList, {
                    'ids': [
                      for (final key in db.list(activeList))
                        if (db.excluded(key))
                          key
                        else if (ordered.moveNext())
                          ordered.current,
                    ],
                  });
                }
                if (v == 'Pin')
                  await db.patch(activeList, {
                    'pin': db.data[activeList]?['pin'] != true,
                  });
                if (v == 'Sync playlist') {
                  link.text = db.data[activeList]!['url'];
                  go(2);
                  if (db.local['notice'] == true)
                    await importer.fetch(link.text);
                }
                if (v == 'Delete' && await confirm('Delete playlist?', name)) {
                  await db.put(activeList, null);
                  activeList = '';
                }
                if (['M3U8', 'PLS', 'Text'].contains(v)) {
                  final folder = await FilePicker.platform.getDirectoryPath();
                  if (folder == null) return;
                  final path = p.join(
                    folder,
                    '${safe(name)}.${v == "Text" ? "txt" : v.toLowerCase()}',
                  );
                  if (await File(path).exists() &&
                      !await confirm('Overwrite?', path))
                    return;
                  await File(path).writeAsString(
                    v == 'Text'
                        ? ids
                              .map((i) => '${d.artist(i)} - ${d.title(i)}')
                              .join('\n')
                        : playlist(ids.map(d.song).toList(), v == 'PLS'),
                  );
                  say(path);
                }
              }),
            ),
          ]),
          Expanded(child: trackList(ids)),
        ],
      );
    }
    return scroll([
      wrap([
        button(
          'Import playlist',
          Icons.file_open_outlined,
          () => run(() async {
            final file = (await FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: ['m3u', 'm3u8', 'pls'],
            ))?.files.single.path;
            if (file != null) await importList(db, file);
          }),
        ),
        button('Save queue', Icons.add, () => run(() => saveList(d.ids))),
        button(
          'Smart playlist',
          Icons.auto_awesome,
          () => run(() => editSmart()),
        ),
      ]),
      heading('Your playlists'),
      if (lists.isEmpty)
        const Text('Add songs from the library or save your queue.'),
      for (final k in lists)
        ListTile(
          leading: k.startsWith('smart:')
              ? const Icon(Icons.auto_awesome)
              : db.visibleList(k).isEmpty
              ? const Icon(Icons.queue_music)
              : art(db.visibleList(k).first, 48),
          title: Text(k.substring(k.startsWith('smart:') ? 6 : 5)),
          subtitle: Text(
            k.startsWith('smart:')
                ? 'Smart · Rules · ${db.data[k]!['rules'].length}'
                : '${db.visibleList(k).length} tracks',
          ),
          trailing: Icon(
            db.data[k]!['pin'] == true ? Icons.push_pin : Icons.chevron_right,
          ),
          onTap: () {
            activeList = k;
            update();
          },
        ),
      if (db.keys('mix:').isNotEmpty) heading('Mashups'),
      for (final k in db.keys('mix:'))
        ListTile(
          title: Text(k.substring(4)),
          leading: const Icon(Icons.graphic_eq),
          onTap: () {
            clips
              ..clear()
              ..addAll(
                (db.data[k]!['clips'] as List).map((v) => RowData.from(v)),
              );
            layer = db.data[k]!['layer'];
            overlap = db.data[k]!['overlap'];
            go(4);
          },
        ),
    ]);
  }

  Widget queueView() => Column(
    children: [
      wrap([
        button('Save playlist', Icons.save, () => run(() => saveList(d.ids))),
        button(
          'Clear',
          Icons.clear_all,
          () => run(() async {
            await d.stop();
            d.ids = [];
            d.index = 0;
            await d.save();
            go(0);
          }),
        ),
      ]),
      Expanded(
        child: ReorderableListView.builder(
          itemCount: d.ids.length,
          onReorderItem: (a, b) {
            d.ids.insert(b, d.ids.removeAt(a));
            if (d.index == a) {
              d.index = b;
            } else if (a < d.index && b >= d.index) {
              d.index--;
            } else if (a > d.index && b <= d.index) {
              d.index++;
            }
            d.save();
            update();
          },
          itemBuilder: (_, i) => ListTile(
            key: ValueKey(i),
            selected: i == d.index,
            title: Text(d.title(d.ids[i])),
            onTap: () => d.open(i),
            leading: icon(
              Icons.close,
              'Remove',
              () => run(() async {
                d.ids.removeAt(i);
                if (i < d.index) {
                  d.index--;
                } else if (i == d.index && d.ids.isNotEmpty) {
                  await d.open(i % d.ids.length, start: d.engine.state.playing);
                }
                if (d.ids.isEmpty) {
                  await d.stop();
                  d.index = 0;
                }
                await d.save();
              }),
            ),
          ),
        ),
      ),
    ],
  );
  Widget playing() {
    final id = d.id;
    if (id == null) return const Text('Queue empty');
    return scroll([
      coverStage(id),
      Center(child: heading(d.title(id))),
      Center(child: Text(d.artist(id))),
      Slider(
        value: d.position.clamp(0, d.duration).toDouble(),
        max: max(1, d.duration).toDouble(),
        onChanged: (v) => d.seek(Duration(seconds: v.round())),
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(time(d.position)), Text(time(d.duration))],
      ),
      Center(
        child: wrap([
          icon(Icons.shuffle, 'Shuffle', () {
            d.shuffle = !d.shuffle;
            d.preload();
            update();
          }, active: d.shuffle),
          icon(Icons.skip_previous, 'Previous', d.skipToPrevious),
          IconButton.filled(
            iconSize: 38,
            onPressed: d.toggle,
            icon: Icon(d.engine.state.playing ? Icons.pause : Icons.play_arrow),
          ),
          icon(Icons.skip_next, 'Next', d.skipToNext),
          icon(d.repeat == 2 ? Icons.repeat_one : Icons.repeat, 'Repeat', () {
            d.repeat = (d.repeat + 1) % 3;
            d.preload();
            update();
          }, active: d.repeat != 0),
          favorite(id),
        ]),
      ),
      Center(
        child: wrap([
          for (final i in [7, 8, 9]) button(pages[i], icons[i], () => go(i)),
          select(
            'Sleep',
            [
              'Off',
              '5',
              '10',
              '15',
              '30',
              '45',
              '60',
              'Custom',
              'End of track',
              'N tracks',
            ],
            d.remaining == null ? 'Timer' : time(max(0, d.remaining!)),
            (v) => run(() async {
              d.until = null;
              d.tracksLeft = null;
              if (v == 'End of track') {
                d.tracksLeft = 1;
              } else if (v == 'N tracks') {
                d.tracksLeft = int.tryParse(await ask('Track count') ?? '');
              } else if (v != 'Off') {
                final n = int.tryParse(
                  v == 'Custom' ? await ask('Minutes') ?? '' : v,
                );
                if (n != null)
                  d.until = DateTime.now().add(Duration(minutes: n));
              }
              d.preload();
              d.volume();
            }),
          ),
        ]),
      ),
      range('Speed', prefs['speed'] ?? 1, .5, 2, (v) {
        setting('speed', v);
        d.engine.setRate(v);
      }, steps: 15),
    ]);
  }

  Widget stats() {
    final plays = db
        .keys('play:')
        .where((k) => !db.excluded(db.data[k]!['id']));
    return scroll([
      heading('${songs.length} tracks'),
      Text(
        '${plays.length} plays · ${plays.where((e) => db.data[e]!["complete"] == true).length} completed',
      ),
      heading('Recent activity'),
      for (final k in (plays.toList()..sort()).reversed.take(100))
        ListTile(
          title: Text(d.title(db.data[k]!['id'])),
          subtitle: Text(
            DateTime.fromMicrosecondsSinceEpoch(
              int.parse(k.split(':')[1]),
            ).toString(),
          ),
        ),
    ]);
  }
}
