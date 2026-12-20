part of 'main.dart';

const _skins = {
  'Midnight FM': (0xff091529, 0xff5ae4ff, 0xff4254cc),
  'Cherry Tape': (0xff230f1e, 0xffff789b, 0xffbc293f),
  'Evergreen': (0xff071e19, 0xff73f4b6, 0xff087368),
  'Amber Hi-Fi': (0xff1b1714, 0xffffb34a, 0xffb2521e),
  'Ultraviolet': (0xff160d2b, 0xffca91ff, 0xff723ad9),
  'Graphite': (0xff161719, 0xffdedfe3, 0xff545861),
  'Matcha': (0xffeff3df, 0xff396334, 0xff647f47),
  'Porcelain': (0xffeef5ff, 0xff2654ae, 0xff326cb7),
  'Peach Vinyl': (0xffffede1, 0xffa03629, 0xffc45337),
};

Color _ink(Color c) =>
    c.computeLuminance() > .179 ? Colors.black : Colors.white;
String _hex(Color c) =>
    c.toARGB32().toRadixString(16).substring(2).toUpperCase();

ColorScheme jugniScheme(RowData prefs, bool dark) {
  final bg = Color(
    prefs['background'] ??
        (prefs['theme'] == 'AMOLED'
            ? 0xff000000
            : dark
            ? 0xff100e17
            : 0xfffaf8f6),
  );
  final accent = Color(prefs['color'] ?? colors.first);
  final ink = _ink(bg);
  Color layer(double amount) => Color.lerp(bg, ink, amount)!;
  return ColorScheme.fromSeed(
    seedColor: accent,
    brightness: ink == Colors.white ? Brightness.dark : Brightness.light,
  ).copyWith(
    primary: accent,
    onPrimary: _ink(accent),
    surface: bg,
    onSurface: ink,
    onSurfaceVariant: layer(.82),
    surfaceContainerLowest: bg,
    surfaceContainerLow: layer(.04),
    surfaceContainer: layer(.075),
    surfaceContainerHigh: layer(.11),
    surfaceContainerHighest: layer(.15),
    outline: layer(.6),
    outlineVariant: layer(.23),
  );
}

class _Caption extends StatelessWidget {
  const _Caption();
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mini = context.select<Deck, bool>((d) => d.compact);
    void command(String name) => Deck.desktop.invokeMethod<void>(name);
    Widget control(String name, String label, IconData icon) => SizedBox(
      width: 46,
      height: double.infinity,
      child: IconButton(
        style: IconButton.styleFrom(
          shape: const RoundedRectangleBorder(),
          hoverColor: name == 'close'
              ? const Color(0xffcf2846)
              : scheme.surfaceContainerHighest,
        ),
        padding: EdgeInsets.zero,
        icon: Icon(icon, size: 16, semanticLabel: label),
        onPressed: () => command(name),
      ),
    );
    return Material(
      color: scheme.surfaceContainerLow,
      child: SizedBox(
        height: mini ? 30 : 36,
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => command('drag'),
                onDoubleTap: () => command('maximize'),
                child: SizedBox.expand(
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Image.asset('src/logo_2.png', width: 22, height: 22),
                      const SizedBox(width: 8),
                      const Flexible(
                        child: Text(
                          'Jugni',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            control('minimize', 'Minimize', Icons.remove),
            control(
              'maximize',
              mini ? 'Restore window' : 'Maximize or restore',
              mini ? Icons.open_in_full : Icons.crop_square,
            ),
            control('close', 'Close', Icons.close),
          ],
        ),
      ),
    );
  }
}

extension _Appearance on _HomeState {
  Future<void> applySkin(String name) async {
    final skin = _skins[name];
    await db.patch('settings', {
      'theme': name,
      'background': skin?.$1,
      'color': skin?.$2 ?? colors.first,
      'scene': skin == null ? 'Aurora' : 'Theme',
    });
    d.refresh();
    update();
  }

  Widget appearance() {
    final selected = prefs['theme'] ?? 'Dark';
    Widget picker(String label, String key, Color value) => OutlinedButton.icon(
      icon: CircleAvatar(
        radius: 10,
        backgroundColor: value,
        child: Icon(Icons.colorize, size: 13, color: _ink(value)),
      ),
      label: Text('$label  #${_hex(value)}'),
      onPressed: () async {
        final picked = await showDialog<Color>(
          context: context,
          builder: (_) => _Spectrum(label, value),
        );
        if (picked != null && mounted) await setting(key, picked.toARGB32());
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        wrap([
          for (final name in ['Dark', 'Light', 'AMOLED', 'System'])
            ChoiceChip(
              label: Text(name),
              selected: selected == name,
              onSelected: (_) => run(() => applySkin(name)),
            ),
        ]),
        const SizedBox(height: 12),
        wrap([
          for (final entry in _skins.entries)
            Material(
              color: Color(entry.value.$1),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: selected == entry.key ? cs.primary : cs.outlineVariant,
                  width: selected == entry.key ? 2 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => run(() => applySkin(entry.key)),
                child: SizedBox(
                  width: 144,
                  height: 78,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.album,
                              size: 23,
                              color: Color(entry.value.$2),
                            ),
                            const SizedBox(width: 7),
                            for (final h in [7, 15, 10, 19, 12, 6, 12, 9])
                              Container(
                                width: 3,
                                height: h.toDouble(),
                                margin: const EdgeInsets.only(right: 3),
                                color: Color(entry.value.$3),
                              ),
                            const Spacer(),
                            if (selected == entry.key)
                              Icon(
                                Icons.check,
                                size: 16,
                                color: Color(entry.value.$2),
                              ),
                          ],
                        ),
                        Flexible(
                          child: FittedBox(
                            child: Text(
                              entry.key,
                              style: TextStyle(
                                color: _ink(Color(entry.value.$1)),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 14),
        wrap([
          picker('Accent', 'color', cs.primary),
          picker('Background', 'background', cs.surface),
          TextButton(
            onPressed: () => run(() => applySkin(selected)),
            child: const Text('Reset colors'),
          ),
        ]),
      ],
    );
  }
}

class _Spectrum extends StatefulWidget {
  final String label;
  final Color initial;
  const _Spectrum(this.label, this.initial);
  @override
  State<_Spectrum> createState() => _SpectrumState();
}

class _SpectrumState extends State<_Spectrum> {
  late HSVColor hsv = HSVColor.fromColor(widget.initial);
  late final field = TextEditingController(text: _hex(widget.initial));
  bool invalid = false;
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void change(HSVColor value) => setState(() {
    hsv = value;
    field.text = _hex(value.toColor());
    invalid = false;
  });

  @override
  Widget build(BuildContext context) {
    final color = hsv.toColor();
    return AlertDialog(
      insetPadding: const EdgeInsets.all(18),
      title: Text('${widget.label} color'),
      scrollable: true,
      content: SizedBox(
        width: 330,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Builder(
              builder: (plane) {
                void pick(Offset pos) => change(
                  hsv
                      .withSaturation((pos.dx / plane.size!.width).clamp(0, 1))
                      .withValue((1 - pos.dy / 160).clamp(0, 1)),
                );
                return GestureDetector(
                  onPanDown: (e) => pick(e.localPosition),
                  onPanUpdate: (e) => pick(e.localPosition),
                  child: Container(
                    height: 160,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.white,
                          hsv.withSaturation(1).withValue(1).toColor(),
                        ],
                      ),
                    ),
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black],
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Align(
                            alignment: Alignment(
                              2 * hsv.saturation - 1,
                              1 - 2 * hsv.value,
                            ),
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _ink(color),
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            Container(
              height: 8,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    for (int i = 0; i <= 6; i++)
                      HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor(),
                  ],
                ),
              ),
            ),
            Slider(
              value: hsv.hue,
              max: 360,
              label: 'Hue',
              padding: EdgeInsets.zero,
              onChanged: (h) => change(hsv.withHue(h)),
            ),
            Row(
              children: [
                CircleAvatar(backgroundColor: color, radius: 20),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    controller: field,
                    decoration: InputDecoration(
                      labelText: 'Hex',
                      hintText: 'RRGGBB',
                      errorText: invalid ? 'Use six hex digits' : null,
                    ),
                    onChanged: (text) => setState(() {
                      final hex = text.trim().replaceFirst(RegExp(r'^#'), '');
                      invalid = !RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(hex);
                      if (!invalid)
                        hsv = HSVColor.fromColor(
                          Color(0xff000000 | int.parse(hex, radix: 16)),
                        );
                    }),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: invalid ? null : () => Navigator.pop(context, color),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
