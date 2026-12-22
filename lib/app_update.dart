part of 'updates.dart';

class AppUpdate {
  final String tag, url, digest, name;
  final int size;
  const AppUpdate(this.tag, this.url, this.digest, this.name, this.size);

  static AppUpdate? select(RowData release, String repo, {List<String>? abis}) {
    final tag = releaseTag(release);
    if (release['draft'] == true ||
        release['prerelease'] == true ||
        !newerApp(tag))
      return null;
    final names = abis == null
        ? ['Jugni-windows-x64.zip', 'Jugni-windows.zip']
        : [
            for (final abi in abis)
              if (['arm64-v8a', 'armeabi-v7a', 'x86_64'].contains(abi))
                'app-$abi-release.apk',
          ];
    final assets = (release['assets'] as List).cast<RowData>();
    for (final name in names) {
      final matches = assets.where((a) => a['name'] == name);
      if (matches.isEmpty) continue;
      final asset = matches.single;
      final url = 'https://github.com/$repo/releases/download/$tag/$name';
      final digest = asset['digest'];
      final size = asset['size'];
      if (asset['browser_download_url'] != url ||
          digest is! String ||
          !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest) ||
          size is! int ||
          size <= 0 ||
          size > 1024 * 1024 * 1024) {
        throw const FormatException(
          'Missing or invalid release verification details',
        );
      }
      return AppUpdate(tag, url, digest.substring(7), name, size);
    }
    throw const FormatException('No compatible Jugni update for this device');
  }

  Future<File> download(Directory cache, void Function(int) progress) async {
    await cache.create(recursive: true);
    final file = File(
      p.join(cache.path, name.endsWith('.apk') ? 'jugni.apk' : 'jugni.zip'),
    );
    if (await file.exists() &&
        await file.length() == size &&
        await fileId(file.path) == digest)
      return file;
    final partial = File('${file.path}.part');
    try {
      await verifiedDownload(
        url,
        digest,
        partial,
        size: size,
        progress: progress,
      );
      return await partial.rename(file.path);
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  }
}

void unpackApp(String archivePath, String target) {
  final source = InputFileStream(archivePath);
  try {
    final archive = ZipDecoder().decodeStream(source);
    final names = <String>{};
    var total = 0;
    for (final entry in archive.files) {
      final name = entry.name.replaceAll('\\', '/');
      if (entry.isSymbolicLink) throw const FormatException('Unsafe link');
      if (!entry.isFile) continue;
      final parts = name.split('/');
      if (parts.any(
            (s) =>
                s.isEmpty ||
                s.endsWith('.') ||
                s.endsWith(' ') ||
                RegExp(r'[<>:"|?*\x00-\x1f]').hasMatch(s) ||
                RegExp(
                  r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)',
                  caseSensitive: false,
                ).hasMatch(s),
          ) ||
          !names.add(name.toLowerCase()) ||
          (total += entry.size) > 2 * 1024 * 1024 * 1024) {
        throw const FormatException('Unsafe Windows update');
      }
      final file = File(p.joinAll([target, ...parts]));
      file.parent.createSync(recursive: true);
      final output = OutputFileStream(file.path);
      try {
        entry.writeContent(output);
      } finally {
        output.closeSync();
      }
      if (file.lengthSync() != entry.size)
        throw const FormatException('Incomplete Windows update');
    }
    if (!names.containsAll([
      'jugni.exe',
      'data/app.so',
      'flutter_windows.dll',
    ])) {
      throw const FormatException('Missing Windows application files');
    }
  } finally {
    source.closeSync();
  }
}

Future<void> startWindowsUpdate(File zip) async {
  final root = File(Platform.resolvedExecutable).parent;
  final stage = await root.createTemp('.jugni-update-');
  try {
    final payload = p.join(stage.path, 'new');
    final path = zip.path;
    await Isolate.run(() => unpackApp(path, payload));
    final helper = await File(
      p.join(root.path, 'jugni-update.exe'),
    ).copy(p.join(stage.path, 'apply.exe'));
    await zip.delete();
    await Process.start(
      helper.path,
      ['$pid'],
      workingDirectory: stage.path,
      mode: ProcessStartMode.detached,
    );
  } catch (_) {
    await stage.delete(recursive: true);
    rethrow;
  }
}
