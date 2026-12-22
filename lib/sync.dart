import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'core.dart';
import 'envelope.dart';
import 'store.dart';
import 'media.dart';
part 'jugni_cloud.dart';

const vault = FlutterSecureStorage();
Future<RowData> credentials() async =>
    jsonDecode(await vault.read(key: 'connection') ?? '{}');

bool canSchedule(RowData local, int flags) =>
    (local['wifi'] != true || flags & 1 != 0) &&
    (local['power'] != true || flags & 2 != 0);

const chunkSize = 8 * 1024 * 1024;
final _digest = RegExp(r'^[a-f0-9]{64}$');
Iterable<String> audioKeys(RowData s) sync* {
  final String hash = s['hash'];
  if (!_digest.hasMatch(hash))
    throw const FormatException('Invalid cloud hash');
  final int parts = s['parts'] ?? 1;
  if (parts < 1 || parts > 100000)
    throw const FormatException('Invalid part count');
  for (var i = 0; i < parts; i++) {
    yield parts == 1 ? hash : '$hash.part$i';
  }
}

Iterable<String> _objects(RowData row) sync* {
  yield* audioKeys(row);
  final artwork = row['artwork'];
  if (artwork is String && _digest.hasMatch(artwork)) yield artwork;
}

class Remote {
  Remote(this.config);
  final RowData config;
  String get passphrase => config[passphraseLabel] ?? '';
  bool get s3 => config['type'] == 'S3';
  Future<http.Response> request(
    String method,
    String key, [
    List<int>? bytes,
    String? version,
  ]) async {
    if (config['type'] == jugniCloud)
      return cloudRequest(config, method, key, bytes, version);
    if (config.isEmpty)
      throw Exception('Connect a cloud account in Settings first');
    final base = Uri.parse(config['Endpoint']);
    if (base.scheme != 'https' || base.userInfo.isNotEmpty)
      throw Exception('An HTTPS endpoint is required');
    final uri = base.replace(
      pathSegments: [
        ...base.pathSegments.where((s) => s.isNotEmpty),
        if (s3) config['Bucket'],
        ...config['Prefix'].toString().split('/').where((s) => s.isNotEmpty),
        key,
      ],
    );
    final user = config['Username / access key'],
        secret = config['Password / secret key'];
    final headers = <String, String>{};
    if (version != null)
      headers[version == '*' ? 'If-None-Match' : 'If-Match'] = version;
    if (s3) {
      final date =
          DateTime.now()
              .toUtc()
              .toIso8601String()
              .split('.')
              .first
              .replaceAll(RegExp('[-:]'), '') +
          'Z';
      final day = date.substring(0, 8);
      final region = config['Region'];
      final scope = '$day/$region/s3/aws4_request';
      final digest = sha256.convert(bytes ?? []).toString();
      const signed = 'host;x-amz-content-sha256;x-amz-date';
      final canonical =
          '$method\n${uri.path}\n\nhost:${uri.authority}\nx-amz-content-sha256:$digest\nx-amz-date:$date\n\n$signed\n$digest';
      final sign =
          'AWS4-HMAC-SHA256\n$date\n$scope\n${sha256.convert(utf8.encode(canonical))}';
      var k = utf8.encode('AWS4$secret').toList();
      for (final part in [day, region, 's3', 'aws4_request', sign]) {
        k = Hmac(sha256, k).convert(utf8.encode(part)).bytes;
      }
      headers.addAll({
        'x-amz-content-sha256': digest,
        'x-amz-date': date,
        'Authorization':
            'AWS4-HMAC-SHA256 Credential=$user/$scope, SignedHeaders=$signed, Signature=${Digest(k)}',
      });
    } else {
      headers['Authorization'] =
          'Basic ${base64Encode(utf8.encode("$user:$secret"))}';
    }
    for (var i = 0; ; i++) {
      try {
        final req = http.Request(method, uri)
          ..followRedirects = false
          ..headers.addAll(headers);
        if (bytes != null) req.bodyBytes = bytes;
        final response = await http.Response.fromStream(
          await req.send().timeout(const Duration(minutes: 3)),
        ).timeout(const Duration(minutes: 3));
        if (response.statusCode == 404 && method != 'PUT' ||
            response.statusCode ~/ 100 == 2)
          return response;
        throw Exception('Storage returned ${response.statusCode}');
      } catch (_) {
        if (i >= 2) rethrow;
        await Future<void>.delayed(Duration(seconds: 1 << i));
      }
    }
  }

  Future<void> test() async {
    final name = 'probe-${DateTime.now().microsecondsSinceEpoch}';
    await request('PUT', name, await seal(name, [1], passphrase), '*');
    try {
      final probe = await request('GET', name);
      if (probe.statusCode != 200 ||
          (await unseal(name, probe.bodyBytes, passphrase)).single != 1)
        throw Exception('Cannot read storage');
    } finally {
      await request('DELETE', name);
    }
  }

  Future<void> sync(Store store) async {
    final state = await request('GET', 'library.json');
    if (state.statusCode != 200 && state.statusCode != 404)
      throw Exception('Cannot read remote state');
    final remoteData = state.statusCode == 200
        ? jsonDecode(
                utf8.decode(
                  await unseal('library.json', state.bodyBytes, passphrase),
                ),
              )
              as RowData
        : <String, dynamic>{};
    await store.merge(remoteData);
    final retired = <String>{};
    final uploaded = <String>{};
    for (final e in remoteData.entries) {
      if (e.key.startsWith('cloud:') && e.value['value'] != null)
        retired.addAll(_objects(e.value['value']));
    }
    final folders = List<String>.from(store.local['mirror'] ?? []);
    for (final id in store.keys('song:').toList()) {
      if (store.excluded(id)) continue;
      final row = store.data[id];
      if (row == null || row['path'] is! String) continue;
      final String path = row['path'];
      if (row['missing'] == true ||
          row['error'] != null ||
          row['project'] == true ||
          row['offline'] == true ||
          !folders.any(
            (dir) => dir.startsWith('content://')
                ? row['tree'] == dir
                : p.isWithin(dir, path),
          ))
        continue;
      final previous = remoteData['cloud:$id']?['value'];
      if (previous != null &&
          previous['modified'] == row['modified'] &&
          previous['size'] == row['size'] &&
          previous['hash'] == store.data['cloud:$id']?['hash'])
        continue;
      final document = path.startsWith('content://');
      final file = File(
        document
            ? (await musicFolders.invokeMethod<String>('stage', path))!
            : path,
      );
      try {
        final hash = await fileId(file.path);
        final length = await file.length();
        if (length == 0 || length > chunkSize * 100000)
          throw Exception('Invalid audio size');
        final parts = (length / chunkSize).ceil();
        final entry = <String, dynamic>{
          for (final k in [
            ...fields,
            'length',
            'added',
            'modified',
            'downloaded',
          ])
            if (k != 'cover' && row[k] != null) k: row[k],
          'size': length,
          'path': p.basename(row['display'] ?? path),
          'hash': hash,
          if (parts > 1) 'parts': parts,
        };
        if (config['type'] == jugniCloud && row['cover'] is String) {
          final cover = File(row['cover']);
          if (['jpg', 'jpeg', 'png', 'webp'].contains(ext(cover.path)) &&
              await cover.exists() &&
              await cover.length() <= chunkSize) {
            final image = await cover.readAsBytes();
            if (image.isNotEmpty) {
              final id = sha256.convert(image).toString();
              await request('PUT', id, image);
              entry['artwork'] = id;
            }
          }
        }
        final checkpoint = 'transfer:$scope:$hash';
        final start = store.data[checkpoint]?['next'] ?? 0;
        var index = 0;
        for (final key in audioKeys(entry)) {
          final n = index++;
          if (n < start && (await request('HEAD', key)).statusCode == 200)
            continue;
          final bytes =
              (await file
                      .openRead(
                        n * chunkSize,
                        ((n + 1) * chunkSize).clamp(0, length),
                      )
                      .fold(
                        BytesBuilder(copy: false),
                        (buffer, data) => buffer..add(data),
                      ))
                  .takeBytes();
          await request('PUT', key, await seal(key, bytes, passphrase));
          if (parts > 1) await store.patch(checkpoint, {'next': index});
        }
        if (await fileId(file.path) != hash)
          throw Exception('Song changed during upload. Retry sync.');
        await store.put('cloud:$id', entry);
        uploaded.add('cloud:$id');
        if (parts > 1) await store.put(checkpoint, null);
      } finally {
        if (document) await file.delete();
      }
    }
    final snapshot = store.export();
    // Never publish another provider's audio references into a new account.
    snapshot.removeWhere(
      (k, v) =>
          k.startsWith('cloud:') && !uploaded.contains(k) && v['value'] != null,
    );
    for (final e in remoteData.entries) {
      if (e.key.startsWith('cloud:') && !snapshot.containsKey(e.key))
        snapshot[e.key] = e.value;
    }
    retired.removeAll(liveKeys(store));
    await request(
      'PUT',
      'library.json',
      await seal('library.json', utf8.encode(jsonEncode(snapshot)), passphrase),
      state.statusCode == 404 ? '*' : state.headers['etag'],
    );
    if (retired.isNotEmpty)
      await store.patch('retired:$scope', {
        'keys': {...pending(store), ...retired}.toList(),
      });
    await store.patch('local', {
      'lastSync': DateTime.now().toString().split('.').first,
    });
  }

  String get scope => identity(
    jsonEncode([
      config['type'],
      config['Endpoint'],
      config['Bucket'],
      config['Prefix'],
    ]),
  );
  Set<String> liveKeys(Store store) =>
      store.keys('cloud:').expand((id) => _objects(store.data[id]!)).toSet();
  Set<String> pending(Store store) =>
      Set<String>.from(store.data['retired:$scope']?['keys'] ?? []);

  Future<int> cleanup(Store store) async {
    final keys = pending(store)..removeAll(liveKeys(store));
    if (keys.isEmpty) return 0;
    final state = await request('GET', 'library.json');
    if (state.statusCode != 200)
      throw Exception('Cannot verify remote library');
    final RowData remote = jsonDecode(
      utf8.decode(await unseal('library.json', state.bodyBytes, passphrase)),
    );
    for (final e in remote.entries) {
      if (e.key.startsWith('cloud:') && e.value['value'] != null)
        keys.removeAll(_objects(e.value['value']));
    }
    for (final key in keys) {
      if (!RegExp(r'^[a-f0-9]{64}(\.part[0-9]+)?$').hasMatch(key))
        throw Exception('Invalid object');
      await request('DELETE', key);
    }
    await store.put('retired:$scope', null);
    return keys.length;
  }

  static final _downloading = <String, Future<void>>{};
  Future<void> offline(Store store, String id) async {
    final s = store.data['cloud:$id']!;
    final String hash = s['hash'];
    if (!_digest.hasMatch(hash) ||
        ![
          ...audio.split(' '),
          'oga',
          'mka',
          'aifc',
          'amr',
          '3ga',
          'mid',
          'midi',
        ].contains(ext(s['path'])))
      throw Exception('Invalid cloud file');
    final file = File('${store.root}/$hash.${ext(s["path"])}');
    await (_downloading[file.path] ??= _download(s, file).whenComplete(() {
      _downloading.remove(file.path);
    }));
    String? cover;
    final art = s['artwork'];
    if (config['type'] == jugniCloud &&
        art is String &&
        _digest.hasMatch(art)) {
      try {
        final image = await request('GET', art);
        if (image.statusCode == 200 &&
            sha256.convert(image.bodyBytes).toString() == art) {
          cover = (await File(
            '${store.root}/$art.cover',
          ).writeAsBytes(image.bodyBytes)).path;
        }
      } catch (_) {
        /* A missing cover must not block playback. */
      }
    }
    await store.put(id, {
      ...s,
      'path': file.path,
      'offline': true,
      'cover': ?cover,
    });
  }

  Future<void> _download(RowData s, File file) async {
    final partial = File('${file.path}.partial');
    final done = await partial.exists() ? await partial.length() : 0;
    var index = 0;
    for (final key in audioKeys(s)) {
      final offset = index++ * chunkSize;
      if (done >= offset + chunkSize && (s['parts'] ?? 1) > 1) continue;
      final res = await request('GET', key);
      if (res.statusCode != 200) throw Exception('Missing cloud audio');
      final bytes = await unseal(key, res.bodyBytes, passphrase);
      if (s['parts'] != null && index < s['parts'] && bytes.length != chunkSize)
        throw Exception('Incomplete part');
      final out = await partial.open(mode: FileMode.append);
      try {
        await out.truncate(offset);
        await out.setPosition(offset);
        await out.writeFrom(bytes);
        await out.flush();
      } finally {
        await out.close();
      }
    }
    if (await fileId(partial.path) != s['hash']) {
      await partial.delete();
      throw Exception('Incomplete download');
    }
    await partial.rename(file.path);
  }
}
