part of 'main.dart';

const _defaults = {
  'Search': SingleActivator(LogicalKeyboardKey.keyF, control: true),
  'Play or pause': SingleActivator(LogicalKeyboardKey.space),
  'Next track': SingleActivator(LogicalKeyboardKey.arrowRight, control: true),
  'Previous track': SingleActivator(
    LogicalKeyboardKey.arrowLeft,
    control: true,
  ),
  'Forward 10 seconds': SingleActivator(LogicalKeyboardKey.arrowRight),
  'Back 10 seconds': SingleActivator(LogicalKeyboardKey.arrowLeft),
  'Mute': SingleActivator(LogicalKeyboardKey.keyM, control: true),
  'Queue': SingleActivator(LogicalKeyboardKey.keyQ, control: true),
  'Playlists': SingleActivator(LogicalKeyboardKey.keyP, control: true),
  'Favorite': SingleActivator(LogicalKeyboardKey.keyL, control: true),
  'Mini player': SingleActivator(
    LogicalKeyboardKey.keyM,
    control: true,
    shift: true,
  ),
};
const _mediaKeys = [
  LogicalKeyboardKey.mediaPlayPause,
  LogicalKeyboardKey.mediaTrackNext,
  LogicalKeyboardKey.mediaTrackPrevious,
];

String _label(SingleActivator a) => [
  if (a.control) 'Ctrl',
  if (a.alt) 'Alt',
  if (a.shift) 'Shift',
  a.trigger.keyLabel == ' ' ? 'Space' : a.trigger.keyLabel,
].join(' + ');
SingleActivator _binding(String action, RowData saved) {
  final value = saved[action];
  if (value == null) return _defaults[action]!;
  return SingleActivator(
    LogicalKeyboardKey(value[0]),
    control: value[1],
    alt: value[2],
    shift: value[3],
  );
}

extension _Controls on _HomeState {
  KeyEventResult handleShortcut(KeyEvent event) {
    if (!mounted ||
        event is! KeyDownEvent ||
        ModalRoute.of(context)?.isCurrent != true)
      return KeyEventResult.ignored;
    if (FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null &&
        !_mediaKeys.contains(event.logicalKey))
      return KeyEventResult.ignored;
    for (final entry in bindings().entries) {
      if (entry.key.accepts(event, HardwareKeyboard.instance)) {
        entry.value();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  RowData get shortcutsSaved =>
      Map<String, dynamic>.from(db.local['shortcuts'] ?? {});
  Map<ShortcutActivator, VoidCallback> bindings() {
    final saved = shortcutsSaved;
    final actions = <String, VoidCallback>{
      'Search': () {
        go(0);
        focus.requestFocus();
      },
      'Play or pause': d.toggle,
      'Next track': d.skipToNext,
      'Previous track': d.skipToPrevious,
      'Forward 10 seconds': () => d.seek(Duration(seconds: d.position + 10)),
      'Back 10 seconds': () =>
          d.seek(Duration(seconds: max(0, d.position - 10))),
      'Mute': () {
        d.muted = !d.muted;
        d.volume();
        d.refresh();
        update();
      },
      'Queue': () => go(7),
      'Playlists': () => go(1),
      'Favorite': () {
        if (d.id != null) {
          final key = 'like:${d.id}';
          run(
            () =>
                db.put(key, db.data.containsKey(key) ? null : {'liked': true}),
          );
        }
      },
      if (Platform.isWindows) 'Mini player': d.toggleCompact,
    };
    return {
      SingleActivator(_mediaKeys[0]): d.toggle,
      SingleActivator(_mediaKeys[1]): d.skipToNext,
      SingleActivator(_mediaKeys[2]): d.skipToPrevious,
      for (final e in actions.entries) _binding(e.key, saved): e.value,
    };
  }

  Future<void> editShortcuts() async {
    final saved = shortcutsSaved;
    final actions = _defaults.keys.where(
      (e) => Platform.isWindows || e != 'Mini player',
    );
    String? capture, error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Focus(
          autofocus: true,
          onKeyEvent: (_, event) {
            if (capture == null) return KeyEventResult.ignored;
            if (event is! KeyDownEvent) return KeyEventResult.handled;
            final key = event.logicalKey, k = HardwareKeyboard.instance;
            if (key == LogicalKeyboardKey.escape) {
              set(() {
                capture = null;
                error = null;
              });
              return KeyEventResult.handled;
            }
            if ([
              LogicalKeyboardKey.controlLeft,
              LogicalKeyboardKey.controlRight,
              LogicalKeyboardKey.shiftLeft,
              LogicalKeyboardKey.shiftRight,
              LogicalKeyboardKey.altLeft,
              LogicalKeyboardKey.altRight,
              LogicalKeyboardKey.metaLeft,
              LogicalKeyboardKey.metaRight,
            ].contains(key))
              return KeyEventResult.handled;
            final a = SingleActivator(
              key,
              control: k.isControlPressed,
              alt: k.isAltPressed,
              shift: k.isShiftPressed,
            );
            set(() {
              if (k.isMetaPressed ||
                  _mediaKeys.contains(key) ||
                  key == LogicalKeyboardKey.tab ||
                  key == LogicalKeyboardKey.enter ||
                  key.keyLabel.isEmpty) {
                error = 'Choose another key';
                return;
              }
              for (final name in actions) {
                if (name != capture &&
                    _label(_binding(name, saved)) == _label(a)) {
                  error = 'Already assigned to $name';
                  return;
                }
              }
              saved[capture!] = [key.keyId, a.control, a.alt, a.shift];
              capture = null;
              error = null;
            });
            return KeyEventResult.handled;
          },
          child: AlertDialog(
            title: const Text('Keyboard shortcuts'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Select an action and press a key combination on a hardware keyboard. Esc cancels recording.',
                    ),
                    for (final action in actions)
                      ListTile(
                        title: Text(action),
                        subtitle: Text(
                          capture == action
                              ? error ?? 'Press keys…'
                              : _label(_binding(action, saved)),
                        ),
                        selected: capture == action,
                        onTap: () => set(() {
                          capture = action;
                          error = null;
                        }),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => set(() {
                  saved.clear();
                  capture = null;
                  error = null;
                }),
                child: const Text('Reset all'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: capture == null
                    ? () => Navigator.pop(c, true)
                    : null,
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) await setting('shortcuts', saved, local: true);
  }

  List<String> smartIds(RowData config) =>
      smartMatches(config, songs, d.song, db.data);

  Future<void> editSmart([String? key]) async {
    final old = db.data[key] ?? {};
    RowData initial() => {'field': 'Artist', 'op': 'contains', 'value': ''};
    final rules = [
      for (final r in old['rules'] ?? [initial()]) Map<String, dynamic>.from(r),
    ];
    String name = key?.substring(6) ?? '',
        sort = old['sort'] ?? 'Title',
        limit = '${old['limit'] ?? 0}';
    bool any = old['any'] == true, desc = old['desc'] == true;
    RowData config() => {
      'rules': rules,
      'sort': sort,
      'desc': desc,
      'any': any,
      'limit': int.tryParse(limit) ?? 0,
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final clash =
              db.data.containsKey('smart:${name.trim()}') && key == null;
          final valid =
              rules.every(validRule) && (int.tryParse(limit) ?? -1) >= 0;
          return AlertDialog(
            insetPadding: const EdgeInsets.all(14),
            title: const Text('Smart playlist'),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      enabled: key == null,
                      initialValue: name,
                      decoration: InputDecoration(
                        labelText: 'Playlist name',
                        errorText: clash ? 'Name already used' : null,
                      ),
                      onChanged: (v) => set(() => name = v),
                    ),
                    select(
                      'Match',
                      ['All', 'Any'],
                      any ? 'Any' : 'All',
                      (v) => set(() => any = v == 'Any'),
                    ),
                    for (final r in rules)
                      Column(
                        key: ObjectKey(r),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          wrap([
                            select(
                              'Field',
                              [...textFields, ...numberFields, ...flagFields],
                              r['field'],
                              (v) => set(() {
                                r['field'] = v;
                                r['op'] = operatorsFor(v).first;
                                r['value'] = '';
                              }),
                            ),
                            select(
                              'Test',
                              operatorsFor(r['field']),
                              r['op'],
                              (v) => set(() => r['op'] = v),
                            ),
                            if (rules.length > 1)
                              icon(
                                Icons.close,
                                'Remove rule',
                                () => set(() => rules.remove(r)),
                              ),
                          ]),
                          if (!flagFields.contains(r['field']))
                            TextFormField(
                              key: ValueKey(r['field']),
                              initialValue: r['value'],
                              keyboardType: numberFields.contains(r['field'])
                                  ? TextInputType.number
                                  : TextInputType.text,
                              decoration: InputDecoration(
                                labelText: numberFields.contains(r['field'])
                                    ? 'Whole number'
                                    : 'Match text',
                              ),
                              onChanged: (v) => set(() => r['value'] = v),
                            ),
                          const Divider(),
                        ],
                      ),
                    button(
                      'Add rule',
                      Icons.add,
                      () => set(() => rules.add(initial())),
                    ),
                    wrap([
                      select(
                        'Sort',
                        sortFields,
                        sort,
                        (v) => set(() => sort = v),
                      ),
                      select(
                        'Order',
                        ['Ascending', 'Descending'],
                        desc ? 'Descending' : 'Ascending',
                        (v) => set(() => desc = v == 'Descending'),
                      ),
                    ]),
                    TextFormField(
                      initialValue: limit,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Track limit (0 for all)',
                      ),
                      onChanged: (v) => set(() => limit = v),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              Text(
                valid
                    ? 'Matches · ${smartIds(config()).length}'
                    : 'Check rule values and limit',
              ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: valid && !clash && name.trim().isNotEmpty
                    ? () => Navigator.pop(c, true)
                    : null,
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      final target = key ?? 'smart:${name.trim()}';
      await db.patch(target, config());
      activeList = target;
    }
  }
}
