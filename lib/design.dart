part of 'main.dart';

extension _Design on _HomeState {
  Widget brand(double size) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .26),
    child: SizedBox.square(
      dimension: size,
      child: Transform.scale(
        scale: 1.48,
        child: Image.asset(
          'src/logo_2.png',
          fit: BoxFit.cover,
          semanticLabel: appName,
        ),
      ),
    ),
  );
  Widget railLabel(String s) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 22, 0, 8),
    child: Text(
      s,
      style: TextStyle(
        color: cs.onSurfaceVariant,
        fontSize: 10,
        letterSpacing: 2,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
  List<Color> get palette => switch (prefs['scene']) {
    'Theme' => [
      Color.lerp(Colors.black, cs.primary, .16)!,
      Color.lerp(
        Colors.black,
        Color(_skins[prefs['theme']]?.$3 ?? cs.primary.toARGB32()),
        .76,
      )!,
      Color.lerp(Colors.black, cs.primary, .82)!,
    ],
    'Ocean' => const [Color(0xff071829), Color(0xff094477), Color(0xff15b4aa)],
    'Sunset' => const [Color(0xff290e22), Color(0xff992053), Color(0xffff8840)],
    'Minimal' => const [
      Color(0xff18181e),
      Color(0xff2a2930),
      Color(0xff3c3b49),
    ],
    _ => [
      const Color(0xff180e30),
      Color.lerp(
        Color(prefs['color'] ?? colors.first),
        const Color(0xff28093f),
        .62,
      )!,
      const Color(0xfff14186),
    ],
  };
  Widget libraryBanner(List<String> ids) {
    final empty = ids.isEmpty;
    return LayoutBuilder(
      builder: (_, box) {
        final large = box.maxWidth > 560;
        final height = large ? 200.0 : 178.0;
        return Container(
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              colors: palette,
              begin: Alignment.centerLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: _SoundLines())),
              Positioned(
                right: large ? 20 : -42,
                top: large ? -26 : 8,
                child: Transform.rotate(
                  angle: -.18,
                  child: Container(
                    width: large ? 256 : 162,
                    height: large ? 256 : 162,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: SweepGradient(
                        colors: [
                          Color(0xff090812),
                          Color(0xff50445b),
                          Color(0xff11101a),
                          Color(0xff080710),
                          Color(0xff473948),
                          Color(0xff090812),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black54,
                          blurRadius: 28,
                          offset: Offset(-8, 12),
                        ),
                      ],
                    ),
                    child: CustomPaint(
                      foregroundPainter: _Grooves(),
                      child: Center(
                        child: ClipOval(
                          child: empty
                              ? brand(large ? 98 : 62)
                              : art(ids.first, large ? 98 : 62),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        palette.first,
                        palette.first.withValues(alpha: .68),
                        Colors.transparent,
                      ],
                      stops: const [0, .37, .8],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(large ? 24 : 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      empty ? 'WELCOME TO JUGNI' : 'YOUR COLLECTION',
                      style: const TextStyle(
                        color: Color(0xffffcedf),
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                        letterSpacing: 2,
                      ),
                    ),
                    const Spacer(),
                    SizedBox(
                      width: box.maxWidth * .63,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          empty
                              ? 'Your music lives here'
                              : '${ids.length} tracks',
                          style: TextStyle(
                            fontSize: large ? 36 : 26,
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: palette.first,
                            ),
                            icon: Icon(
                              empty ? Icons.folder_open : Icons.shuffle,
                            ),
                            label: Text(
                              empty ? 'Choose folder' : 'Shuffle all',
                            ),
                            onPressed: empty
                                ? () => run(addFolder)
                                : () => d.load([...ids]..shuffle()),
                          ),
                          const SizedBox(width: 8),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                              backgroundColor: Colors.black45,
                            ),
                            onPressed: empty ? () => go(2) : () => d.load(ids),
                            icon: Icon(
                              empty ? Icons.download : Icons.play_arrow,
                            ),
                            label: Text(empty ? 'Import' : 'Play all'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget shortcuts() => LayoutBuilder(
    builder: (_, box) => Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final i in [1, 3, 4, 9])
          SizedBox(
            width:
                (box.maxWidth - 12 * (box.maxWidth > 680 ? 3 : 1)) /
                (box.maxWidth > 680 ? 4 : 2),
            child: Material(
              color: cs.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => go(i),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Icon(
                            icons[i],
                            color: Color(colors[i % colors.length]),
                          ),
                          Icon(Icons.north_east, size: 16, color: cs.outline),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        pages[i],
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
  Widget coverStage(String id) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      gradient: LinearGradient(colors: palette),
    ),
    child: CustomPaint(
      painter: _SoundLines(),
      child: Center(
        child: Container(
          decoration: const BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 32,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: art(id, min(286, MediaQuery.sizeOf(context).width * .58)),
        ),
      ),
    ),
  );
  Widget compactPlayer() => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.space): d.toggle,
      const SingleActivator(LogicalKeyboardKey.escape): d.toggleCompact,
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: d,
          builder: (_, _) => Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: palette),
            ),
            child: Material(
              color: Colors.black45,
              child: Theme(
                data: ThemeData.dark(),
                child: Center(
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              if (d.id == null) brand(50) else art(d.id!, 50),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      d.id == null ? appName : d.title(d.id),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      d.id == null
                                          ? 'Open the library to choose music'
                                          : d.artist(d.id),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (d.id != null) favorite(d.id!),
                              icon(
                                Icons.open_in_full,
                                'Full player',
                                d.toggleCompact,
                              ),
                            ],
                          ),
                          if (d.id != null) ...[
                            SizedBox(
                              height: 30,
                              child: Row(
                                children: [
                                  Text(time(d.position)),
                                  Expanded(
                                    child: Slider(
                                      value: d.position
                                          .clamp(0, d.duration)
                                          .toDouble(),
                                      max: max(1, d.duration).toDouble(),
                                      onChanged: (v) =>
                                          d.seek(Duration(seconds: v.round())),
                                    ),
                                  ),
                                  Text(time(d.duration)),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                icon(
                                  Icons.skip_previous,
                                  'Previous',
                                  d.skipToPrevious,
                                ),
                                IconButton.filled(
                                  tooltip: d.engine.state.playing
                                      ? 'Pause'
                                      : 'Play',
                                  icon: Icon(
                                    d.engine.state.playing
                                        ? Icons.pause
                                        : Icons.play_arrow,
                                  ),
                                  onPressed: d.toggle,
                                ),
                                icon(Icons.skip_next, 'Next', d.skipToNext),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Grooves extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white12
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65;
    for (double r = size.width * .22; r < size.width * .5; r += 3.6) {
      canvas.drawCircle(size.center(Offset.zero), r, paint);
    }
  }

  @override
  bool shouldRepaint(_Grooves old) => false;
}

class _SoundLines extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8;
    for (int i = 0; i < 26; i++) {
      final path = Path();
      for (double x = 0; x <= size.width; x += 3) {
        final t = x / size.width;
        final y =
            size.height *
            (.52 + .25 * sin(t * 8 + i * .08) + .009 * i - .18 * t);
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_SoundLines old) => false;
}
