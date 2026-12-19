import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'core.dart';
import 'envelope.dart';
import 'store.dart';
import 'media.dart';

const vault = FlutterSecureStorage();
Future<RowData> credentials() async =>
    jsonDecode(await vault.read(key: 'connection') ?? '{}');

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
        );
        if (response.statusCode == 404 && method == 'GET' ||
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
    if (state.statusCode == 200)
      await store.merge(
        jsonDecode(
          utf8.decode(
            await unseal('library.json', state.bodyBytes, passphrase),
          ),
        ),
      );
    final folders = List<String>.from(store.local['mirror'] ?? []);
    for (final id in store.keys('song:').toList()) {
      final row = store.data[id]!;
      final String path = row['path'];
      if (row['missing'] == true ||
          row['error'] != null ||
          row['project'] == true ||
          !folders.any((dir) => p.isWithin(dir, path)))
        continue;
      if (store.data['cloud:$id']?['modified'] == row['modified'] &&
          store.data['cloud:$id'] != null)
        continue;
      final hash = await fileId(path);
      await request(
        'PUT',
        hash,
        await seal(hash, await File(path).readAsBytes(), passphrase),
      );
      await store.put('cloud:$id', {
        ...row,
        'path': p.basename(path),
        'cover': null,
        'hash': hash,
      });
    }
    await request(
      'PUT',
      'library.json',
      await seal(
        'library.json',
        utf8.encode(jsonEncode(store.export())),
        passphrase,
      ),
      state.statusCode == 404 ? '*' : state.headers['etag'],
    );
    await store.patch('local', {
      'lastSync': DateTime.now().toString().split('.').first,
    });
  }

  Future<void> offline(Store store, String id) async {
    final s = store.data['cloud:$id']!;
    final String hash = s['hash'];
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
        !audio.split(' ').contains(ext(s['path'])))
      throw Exception('Invalid cloud file');
    final bytes = await unseal(
      hash,
      (await request('GET', hash)).bodyBytes,
      passphrase,
    );
    if (sha256.convert(bytes).toString() != hash)
      throw Exception('Incomplete download');
    final file = await File(
      '${store.root}/$hash.${ext(s["path"])}',
    ).writeAsBytes(bytes, flush: true);
    await store.put(id, {...s, 'path': file.path, 'offline': true});
  }
}
