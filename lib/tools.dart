part of 'main.dart';

extension _Tools on _HomeState {
  Widget imports() {
    final imp = importer;
    final selectedCount = imp.selectedRows.length;
    if (db.local['notice'] != true) return const Text(notice);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'YouTube import (via yt-dlp)',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: link,
                decoration: const InputDecoration(
                  hintText: 'Paste video or playlist link',
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: imp.busy || imp.updating || checkingTools
                  ? null
                  : () => run(() => imp.fetch(link.text)),
              child: const Text('Preview'),
            ),
          ],
        ),
        wrap([
          choice('Format', 'format', [
            'best',
            'mp3',
            'm4a',
            'flac',
            'opus',
            'wav',
          ]),
          choice('kbps', 'quality', ['192', '128', '256', '320']),
          if (imp.busy) ...[
            button('Pause', Icons.pause, () => imp.interrupt(true)),
            button('Cancel', Icons.stop, () => imp.interrupt(false)),
          ] else if (imp.rows.isNotEmpty)
            FilledButton.tonalIcon(
              label: Text(imp.paused ? 'Resume' : 'Download'),
              icon: const Icon(Icons.download, size: 18),
              onPressed: selectedCount == 0 || imp.updating || checkingTools
                  ? null
                  : () => run(() async {
                      if (Platform.isAndroid)
                        await Permission.notification.request();
                      await imp.download(download, (id) async {
                        final recipe = db.data['recipe:Auto']?['steps'];
                        if (recipe != null)
                          await applyChanges(db, {
                            id: calculate(id, recipe),
                          }, false);
                        await cacheWords(id);
                      });
                    }),
            ),
        ]),
        Text(imp.updating ? 'Updating yt-dlp…' : imp.status, maxLines: 2),
        if (imp.rows.isNotEmpty) ...[
          if (imp.rows.length > 1)
            wrap([
              TextButton(
                onPressed: imp.busy || selectedCount == imp.rows.length
                    ? null
                    : () => imp.selectAll(true),
                child: const Text('Select all'),
              ),
              TextButton(
                onPressed: imp.busy || selectedCount == 0
                    ? null
                    : () => imp.selectAll(false),
                child: const Text('Deselect all'),
              ),
              Text('$selectedCount selected'),
              if (selectedCount > 1)
                FilterChip(
                  label: const Text('Create playlist'),
                  selected: imp.createPlaylist,
                  onSelected: imp.busy
                      ? null
                      : (value) {
                          imp.createPlaylist = value;
                          update();
                        },
                ),
            ]),
          LinearProgressIndicator(
            value: selectedCount == 0
                ? 0
                : imp.selectedRows.where((r) => r['progress'] == 1).length /
                      selectedCount,
          ),
          Expanded(
            child: ListView.builder(
              itemCount: imp.rows.length,
              itemBuilder: (_, i) {
                final row = imp.rows[i];
                return CheckboxListTile(
                  value: row['selected'],
                  onChanged: imp.busy
                      ? null
                      : (v) {
                          row['selected'] = v;
                          update();
                        },
                  secondary: row['image'] == null
                      ? null
                      : Image.network(
                          row['image'],
                          width: 60,
                          errorBuilder: (_, _, _) => const Icon(Icons.album),
                        ),
                  title: Text(
                    '${row["index"]}. ${row["title"] ?? "Unavailable"}',
                    maxLines: 2,
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row['error'] ??
                            '${row["uploader"] ?? row["channel"] ?? ""} · ${time((row["duration"] ?? 0).round())}',
                      ),
                      if (row['progress'] != null)
                        LinearProgressIndicator(value: row['progress']),
                    ],
                  ),
                );
              },
            ),
          ),
        ] else if (imp.busy)
          const LinearProgressIndicator(),
      ],
    );
  }

  Future<void> editTags(String id) async {
    final song = d.song(id);
    final data = await form('Track metadata', {
      for (final f in fields) f: song[f] ?? '',
    });
    if (data == null) return;
    data.removeWhere((key, value) => value == (song[key] ?? ''));
    if (data['cover'] == '') data['cover'] = null;
    if (data.isEmpty) return;
    final disk = song['tree'] == null;
    if (await confirm(
      disk ? 'Write tags to file?' : 'Update display in Jugni?',
      diff(id, data),
      disk ? 'Write tags' : 'Save',
    ))
      await applyChanges(db, {id: data}, disk);
  }

  String diff(String id, RowData patch) => [
    d.title(id),
    for (final e in patch.entries)
      '${e.key} · ${d.song(id)[e.key] ?? "—"} → ${e.value ?? "—"}',
  ].join('\n');
  RowData calculate(String id, List steps) {
    final patch = <String, dynamic>{};
    for (final step in steps) {
      patch.addAll(transform({...d.song(id), ...patch}, step));
    }
    return patch;
  }

  Widget cleanup() {
    final ids = songs
        .where(
          (id) =>
              db.data[id] != null &&
              d.song(id)['missing'] != true &&
              d.song(id)['url'] != true,
        )
        .toList();
    final steps = [...rules, rule];
    final fieldsSelected = rule['fields'] as List;
    final tool = rule['tool'];
    String live(String id) {
      try {
        return diff(id, calculate(id, steps));
      } catch (e) {
        return '$e';
      }
    }

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: ids.length + 1,
            itemBuilder: (_, i) {
              if (i == 0)
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    wrap([
                      select('Tool', actions, tool, (v) {
                        rule['tool'] = v;
                        update();
                      }),
                      button('Add step', Icons.add, () {
                        rules.add(jsonDecode(jsonEncode(rule)));
                        update();
                      }),
                      button(
                        'Save recipe',
                        Icons.save,
                        () => run(() async {
                          final name = await ask(
                            'Name it Auto to apply on download',
                          );
                          if (name != null)
                            await db.put('recipe:$name', {
                              'steps': jsonDecode(jsonEncode(steps)),
                            });
                        }),
                      ),
                      if (db.keys('recipe:').isNotEmpty)
                        select(
                          'Recipes',
                          db
                              .keys('recipe:')
                              .map((k) => k.substring(7))
                              .toList(),
                          'Load',
                          (v) {
                            final list =
                                jsonDecode(
                                      jsonEncode(
                                        db.data['recipe:$v']!['steps'],
                                      ),
                                    )
                                    as List;
                            rule
                              ..clear()
                              ..addAll(list.removeLast());
                            rules
                              ..clear()
                              ..addAll(list.cast<RowData>());
                            update();
                          },
                        ),
                    ]),
                    wrap([
                      for (final r in rules)
                        InputChip(
                          label: Text(r['tool']),
                          onDeleted: () {
                            rules.remove(r);
                            update();
                          },
                        ),
                    ]),
                    wrap([
                      for (final key in fields)
                        FilterChip(
                          label: Text(key),
                          selected: fieldsSelected.contains(key),
                          onSelected: (v) {
                            v
                                ? fieldsSelected.add(key)
                                : fieldsSelected.remove(key);
                            update();
                          },
                        ),
                    ]),
                    if ([
                      'Replace',
                      'Remove junk',
                      'From filename',
                    ].contains(tool))
                      TextFormField(
                        key: ValueKey('find$tool'),
                        initialValue: rule['find'],
                        maxLines: tool == 'Remove junk' ? 3 : 1,
                        decoration: InputDecoration(
                          labelText: tool == 'Remove junk'
                              ? 'Extra patterns · one per line, re: for regex'
                              : tool == 'Replace'
                              ? 'Find'
                              : '%artist% - %title%',
                        ),
                        onChanged: (v) {
                          rule['find'] = v;
                          update();
                        },
                      ),
                    if (['Replace', 'Rename', 'Apply cover'].contains(tool))
                      TextFormField(
                        key: ValueKey('value$tool'),
                        initialValue: rule['value'],
                        decoration: InputDecoration(
                          labelText: tool == 'Rename'
                              ? '{artist} - {title}'
                              : tool == 'Apply cover'
                              ? 'Cover image path'
                              : 'Replace with',
                        ),
                        onChanged: (v) {
                          rule['value'] = v;
                          update();
                        },
                      ),
                    SwitchListTile(
                      title: Text(
                        disk ? 'Write changes to files' : 'Display only',
                      ),
                      value: disk,
                      onChanged: (v) {
                        disk = v;
                        update();
                      },
                    ),
                    wrap([
                      button('All', Icons.select_all, () {
                        selected.addAll(ids);
                        update();
                      }),
                      button('None', Icons.deselect, () {
                        selected.clear();
                        update();
                      }),
                      button(
                        'Folder',
                        Icons.folder,
                        () => run(() async {
                          final dir = await FilePicker.platform
                              .getDirectoryPath();
                          if (dir != null)
                            selected
                              ..clear()
                              ..addAll(
                                ids.where(
                                  (id) => p.isWithin(dir, d.song(id)['path']),
                                ),
                              );
                        }),
                      ),
                      button(
                        'Missing art',
                        Icons.image_not_supported_outlined,
                        () {
                          selected
                            ..clear()
                            ..addAll(
                              ids.where((id) => d.song(id)['cover'] == null),
                            );
                          update();
                        },
                      ),
                      button('Duplicates', Icons.copy, () {
                        final seen = <String, List<int>>{};
                        selected.clear();
                        for (final id in ids) {
                          final k = clean(d.title(id)).toLowerCase();
                          final int len = d.song(id)['length'] ?? 0;
                          final times = seen.putIfAbsent(k, () => []);
                          if (times.any((t) => (len - t).abs() <= 2)) {
                            selected.add(id);
                          } else {
                            times.add(len);
                          }
                        }
                        rule['tool'] = 'Hide';
                        disk = false;
                        update();
                      }),
                    ]),
                    heading('Preview'),
                  ],
                );
              final id = ids[i - 1];
              return CheckboxListTile(
                title: Text(live(id)),
                value: selected.contains(id),
                onChanged: (v) {
                  v == true ? selected.add(id) : selected.remove(id);
                  update();
                },
              );
            },
          ),
        ),
        wrap([
          button('Undo last', Icons.undo, () => run(() => undoLast(db))),
          button(
            'Apply · ${selected.length}',
            Icons.check,
            () => run(() async {
              if (selected.isEmpty) return;
              if (steps.any((r) => r['tool'] == 'Rename') &&
                  (!disk || steps.length > 1))
                throw Exception('Rename as a separate file operation');
              if (disk && steps.any((r) => r['tool'] == 'Hide'))
                throw Exception('Hide is display only');
              final changes = {
                for (final id in selected) id: calculate(id, steps),
              };
              if (await confirm(
                disk ? 'Modify files?' : 'Update display?',
                changes.entries.map((e) => diff(e.key, e.value)).join('\n\n'),
              )) {
                await applyChanges(db, changes, disk);
                selected.clear();
                say('Changes applied');
              }
            }),
          ),
        ]),
      ],
    );
  }

  void addClip(String id) {
    clips.add({
      'id': id,
      'start': 0.0,
      'end': max(1, d.song(id)['length'] ?? 1).toDouble(),
      'volume': 1.0,
      'in': 0.0,
      'out': 0.0,
    });
    update();
  }

  Future<void> mix(bool preview) async {
    String output = '${db.root}/preview.wav';
    if (!preview) {
      final answer = await form('Export audio', {'Filename': 'Mix.flac'});
      if (answer == null) return;
      output = p.join(download, safe(answer['Filename']));
      if (!['flac', 'mp3', 'm4a', 'wav'].contains(ext(output)))
        throw Exception('Use flac, mp3, m4a or wav');
      await Directory(download).create(recursive: true);
      if (await File(output).exists())
        throw Exception('Choose another filename');
    }
    await previewPlayer.stop();
    say('Rendering…');
    await render(
      clips,
      [for (final c in clips) d.song(c['id'])['path']],
      output,
      layer,
      overlap,
    );
    if (preview) {
      await d.pause();
      await previewPlayer.open(mk.Media(output));
      say('Playing preview');
    } else {
      await db.put(
        'song:${await fileId(output)}',
        await inspect(output, db.root),
      );
      say(output);
    }
  }

  Widget studio() => scroll([
    wrap([
      button(
        'Add track',
        Icons.add,
        () => run(() async {
          final id = await showDialog<String>(
            context: context,
            builder: (c) {
              final ids = songs;
              return SimpleDialog(
                title: const Text('Choose track'),
                children: [
                  SizedBox(
                    width: 420,
                    height: 360,
                    child: ListView.builder(
                      itemCount: ids.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(d.title(ids[i])),
                        onTap: () => Navigator.pop(c, ids[i]),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
          if (id != null) addClip(id);
        }),
      ),
      button('Preview', Icons.play_arrow, () => run(() => mix(true))),
      icon(Icons.stop, 'Stop', () => this.preview?.stop()),
      button(
        'Save',
        Icons.save,
        () => run(() async {
          final name = await ask('Save mashup');
          if (name != null)
            await db.put('mix:$name', {
              'clips': jsonDecode(jsonEncode(clips)),
              'overlap': overlap,
              'layer': layer,
            });
        }),
      ),
      button('Export', Icons.file_download, () => run(() => mix(false))),
    ]),
    SwitchListTile(
      title: const Text('Layer tracks'),
      value: layer,
      onChanged: (v) {
        layer = v;
        update();
      },
    ),
    if (!layer)
      range('Overlap', overlap, 0, 12, (v) {
        overlap = v;
        update();
      }),
    if (clips.isEmpty)
      const Text(
        'Add two tracks to start. Trim, blend and save without changing the originals.',
      ),
    for (final c in clips)
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              ListTile(
                title: Text(d.title(c['id'])),
                trailing: icon(Icons.close, 'Remove', () {
                  clips.remove(c);
                  update();
                }),
              ),
              FutureBuilder<String>(
                future: waveform(d.song(c['id'])['path'], db.root),
                builder: (_, s) => s.hasData
                    ? Image.file(
                        File(s.data!),
                        height: 68,
                        width: double.infinity,
                        fit: BoxFit.fill,
                      )
                    : Text(
                        s.hasError
                            ? 'Waveform unavailable'
                            : 'Drawing waveform…',
                      ),
              ),
              for (final key in ['start', 'end', 'volume', 'in', 'out'])
                range(
                  key,
                  c[key],
                  0,
                  ['start', 'end'].contains(key)
                      ? max(1, d.song(c['id'])['length'] ?? 1)
                      : key == 'volume'
                      ? 2
                      : 12,
                  (v) {
                    c[key] = v;
                    update();
                  },
                  steps: key == 'volume' ? 20 : null,
                ),
            ],
          ),
        ),
      ),
  ]);
}
