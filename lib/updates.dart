import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:archive/archive_io.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';
import 'core.dart';
import 'media.dart';
part 'app_update.dart';

const jugniVersion = '1.0.2';
const releaseRepo = 'Shivoham-Lab/Jugni';
const nodeBase = 'https://nodejs.org/dist/latest-v24.x';
const ffArchive =
    'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip';
const _headers = {'User-Agent': 'Jugni/$jugniVersion'};
const _timeout = Duration(seconds: 25);

Future<String> _read(String url) async {
  final r = await http.get(Uri.parse(url), headers: _headers).timeout(_timeout);
  if (r.statusCode != 200)
    throw HttpException('Update check returned HTTP ${r.statusCode}');
  return utf8.decode(r.bodyBytes);
}

Future<RowData> latest(String repo) async {
  if (!RegExp(r'^[\w.-]+/[\w.-]+$').hasMatch(repo) ||
      repo.split('/').any((part) => part == '.' || part == '..'))
    throw const FormatException('Enter owner/repository');
  final url = 'https://api.github.com/repos/$repo/releases/latest';
  return jsonDecode(await _read(url));
}

String releaseTag(RowData release) {
  final String tag = release['tag_name'] ?? '';
  if (!RegExp(r'^[a-zA-Z0-9._+-]+$').hasMatch(tag) || tag.startsWith('.'))
    throw const FormatException('Invalid release tag');
  return tag;
}

bool newerApp(String tag) =>
    Version.parse(tag.replaceFirst(RegExp('^v'), '')) >
    Version.parse(jugniVersion);

String checksumFor(String body, {String? file}) {
  for (final line in const LineSplitter().convert(body)) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (file != null &&
        (parts.length < 2 ||
            parts.last.replaceFirst(RegExp(r'^\*'), '') != file))
      continue;
    if (RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(parts.first))
      return parts.first.toLowerCase();
  }
  throw const FormatException('Publisher checksum unavailable');
}

String componentDir(String root, String tool) {
  final folder = p.join(root, 'components', tool);
  if (File(p.join(folder, '$tool.exe')).existsSync() &&
      (tool != 'ffmpeg' || File(p.join(folder, 'ffprobe.exe')).existsSync()))
    return folder;
  return bin;
}

Future<String> toolVersion(String path) async {
  final result = await Process.run(path, [
    p.basename(path).startsWith('ff') ? '-version' : '--version',
  ], stdoutEncoding: const Utf8Codec(allowMalformed: true)).timeout(_timeout);
  if (result.exitCode != 0 || result.stdout.toString().trim().isEmpty)
    throw Exception('Cannot run ${p.basename(path)}');
  return result.stdout
      .toString()
      .trim()
      .split('\n')
      .first
      .split(' Copyright')
      .first
      .trim();
}

Future<void> verifiedDownload(
  String url,
  String digest,
  File target, {
  int? size,
  void Function(int)? progress,
}) async {
  final client = http.Client();
  try {
    final r = await client
        .send(http.Request('GET', Uri.parse(url))..headers.addAll(_headers))
        .timeout(_timeout);
    if (r.statusCode != 200)
      throw HttpException('Download returned HTTP ${r.statusCode}');
    var count = 0;
    await r.stream
        .timeout(const Duration(seconds: 45))
        .map((chunk) {
          count += chunk.length;
          if (size != null && count > size)
            throw const FormatException('Unexpected update size');
          progress?.call(count);
          return chunk;
        })
        .pipe(target.openWrite());
    if (size != null && size != count)
      throw const FormatException('Incomplete update');
    if (await fileId(target.path) != digest)
      throw const FormatException(
        'Update checksum mismatch. Nothing installed.',
      );
  } finally {
    client.close();
  }
}

// Extract only the two known executables. Never use archive paths as destinations.
void unpackFFmpeg(String path, String destination) {
  final source = InputFileStream(path);
  try {
    final archive = ZipDecoder().decodeStream(source);
    for (final name in ['ffmpeg.exe', 'ffprobe.exe']) {
      final entry = archive.files.singleWhere(
        (f) => f.isFile && !f.isSymbolicLink && f.name.endsWith('/bin/$name'),
      );
      final output = OutputFileStream(p.join(destination, name));
      try {
        entry.writeContent(output);
      } finally {
        output.closeSync();
      }
    }
  } finally {
    source.closeSync();
  }
}

Future<String> updateWindowsTool(
  String root,
  String tool, {
  bool nightly = false,
}) async {
  final String url, digest;
  switch (tool) {
    case 'node':
      url = '$nodeBase/win-x64/node.exe';
      digest = checksumFor(
        await _read('$nodeBase/SHASUMS256.txt'),
        file: 'win-x64/node.exe',
      );
    case 'ffmpeg':
      url = ffArchive;
      digest = checksumFor(await _read('$url.sha256'));
    case 'yt-dlp':
      final repo = nightly ? 'yt-dlp/yt-dlp-nightly-builds' : 'yt-dlp/yt-dlp';
      final release = await latest(repo);
      final asset = (release['assets'] as List).singleWhere(
        (a) => a['name'] == 'yt-dlp.exe',
      );
      url =
          'https://github.com/$repo/releases/download/${releaseTag(release)}/yt-dlp.exe';
      digest = checksumFor(
        (asset['digest'] ?? '').toString().replaceFirst('sha256:', ''),
      );
    default:
      throw ArgumentError.value(tool);
  }
  final base = await Directory(
    p.join(root, 'components'),
  ).create(recursive: true);
  final current = Directory(p.join(base.path, tool));
  final marker = File(p.join(current.path, 'digest'));
  final existing = File(p.join(componentDir(root, tool), '$tool.exe'));
  if (existing.existsSync() &&
      (tool == 'ffmpeg'
          ? marker.existsSync() && await marker.readAsString() == digest
          : await fileId(existing.path) == digest)) {
    return toolVersion(existing.path);
  }
  final stage = await base.createTemp('$tool-');
  final previous = Directory(p.join(base.path, '$tool.previous'));
  try {
    final binary = File(p.join(stage.path, '$tool.exe'));
    if (tool == 'ffmpeg') {
      final zip = File(p.join(stage.path, 'tools.zip'));
      await verifiedDownload(url, digest, zip);
      final folder = stage.path;
      final path = zip.path;
      await Isolate.run(() => unpackFFmpeg(path, folder));
      await zip.delete();
      await toolVersion(p.join(folder, 'ffprobe.exe'));
    } else {
      await verifiedDownload(url, digest, binary);
    }
    final version = await toolVersion(binary.path);
    await File(p.join(stage.path, 'digest')).writeAsString(digest);
    if (await current.exists()) {
      if (await previous.exists()) await previous.delete(recursive: true);
      await current.rename(previous.path);
    }
    try {
      await stage.rename(current.path);
    } catch (_) {
      if (!await current.exists() && await previous.exists())
        await previous.rename(current.path);
      rethrow;
    }
    return version;
  } finally {
    if (await stage.exists()) await stage.delete(recursive: true);
  }
}
