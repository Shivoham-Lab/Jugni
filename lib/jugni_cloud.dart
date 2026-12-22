part of 'sync.dart';

const jugniCloud = 'Jugni Cloud';

String projectUrl(String value) {
  final uri = Uri.parse(value.trim());
  if (uri.scheme != 'https' ||
      !RegExp(r'^[a-z0-9-]+\.supabase\.co$').hasMatch(uri.host) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasQuery ||
      uri.hasFragment ||
      !['', '/'].contains(uri.path))
    throw const FormatException('Use your https://project-ref.supabase.co URL');
  return uri.origin;
}

Future<http.Response> _cloudCall(
  String method,
  String url,
  Map<String, String> headers, [
  List<int>? bytes,
]) async {
  final request = http.Request(method, Uri.parse(url))
    ..followRedirects = false
    ..headers.addAll(headers);
  if (bytes != null) request.bodyBytes = bytes;
  return http.Response.fromStream(
    await request.send().timeout(const Duration(seconds: 60)),
  ).timeout(const Duration(minutes: 3));
}

Future<RowData?> cloudAuth(
  String project,
  String key,
  String email,
  String password, {
  bool register = false,
  String? refresh,
}) async {
  final base = projectUrl(project);
  if (!key.startsWith('sb_publishable_'))
    throw const FormatException('Use the Supabase publishable key');
  final path = register
      ? 'signup'
      : refresh == null
      ? 'token?grant_type=password'
      : 'token?grant_type=refresh_token';
  final result = await _cloudCall(
    'POST',
    '$base/auth/v1/$path',
    {'apikey': key, 'Content-Type': 'application/json'},
    utf8.encode(
      jsonEncode(
        refresh == null
            ? {'email': email.trim(), 'password': password}
            : {'refresh_token': refresh},
      ),
    ),
  );
  if (result.statusCode ~/ 100 != 2)
    throw Exception(
      result.statusCode == 429
          ? 'Too many attempts. Try later.'
          : refresh != null
          ? 'Session expired. Sign in again.'
          : register
          ? 'Could not register. Check your email and password requirements.'
          : 'Sign-in failed. Check your credentials and confirm your email.',
    );
  final data = jsonDecode(result.body);
  if (register && data['access_token'] == null) return null;
  final user = data['user'];
  if (user?['id'] == null ||
      data['refresh_token'] == null ||
      data['access_token'] == null)
    throw const FormatException('Invalid account response');
  return {
    'type': jugniCloud,
    'Endpoint': base,
    'Prefix': user['id'],
    'email': user['email'],
    'apikey': key,
    'access': data['access_token'],
    'refresh': data['refresh_token'],
  };
}

Future<RowData>? _refreshing;
Future<void> signOutCloud(RowData config) async {
  try {
    await _cloudCall(
      'POST',
      "${projectUrl(config['Endpoint'])}/auth/v1/logout?scope=local",
      {
        'apikey': config['apikey'],
        'Authorization': 'Bearer ${config['access']}',
      },
    ).timeout(const Duration(seconds: 6));
  } catch (_) {
    /* Local sign-out must work offline. */
  }
}

Future<RowData> _renew(RowData previous) async {
  final latest = await credentials();
  if (latest['type'] != jugniCloud ||
      previous['Prefix'] != latest['Prefix'] ||
      previous['Endpoint'] != latest['Endpoint'])
    throw Exception('Sign in again');
  if (latest['access'] != previous['access']) return latest;
  final next = (await cloudAuth(
    latest['Endpoint'],
    latest['apikey'],
    '',
    '',
    refresh: latest['refresh'],
  ))!;
  if (next['Prefix'] != previous['Prefix'] ||
      (await credentials())['refresh'] != latest['refresh'])
    throw Exception('Account changed');
  await vault.write(key: 'connection', value: jsonEncode(next));
  return next;
}

Future<http.Response> cloudRequest(
  RowData config,
  String method,
  String key,
  List<int>? bytes,
  String? version,
) async {
  final base = projectUrl(config['Endpoint']);
  final state = key == 'library.json';
  final create = version == '*';
  final rev = int.tryParse(version ?? '');
  if (state && method == 'PUT' && !create && rev == null)
    throw Exception('Missing library revision');
  final url = state
      ? '$base/rest/v1/jugni_libraries?select=library,revision${method == 'PUT' && !create ? '&revision=eq.$rev' : ''}'
      : Uri.parse(
          '$base/functions/v1/jugni-media',
        ).replace(queryParameters: {'key': key, 'op': method}).toString();
  final body = state && method == 'PUT'
      ? utf8.encode(
          '{"revision":${(rev ?? 0) + 1},"library":${utf8.decode(bytes!)}}',
        )
      : bytes;
  for (var i = 0; ; i++) {
    try {
      final response = await _cloudCall(
        !state
            ? 'POST'
            : method == 'GET'
            ? 'GET'
            : create
            ? 'POST'
            : 'PATCH',
        url,
        {
          'apikey': config['apikey'],
          'Authorization': 'Bearer ${config['access']}',
          'Content-Type': state
              ? 'application/json'
              : 'application/octet-stream',
          if (state && method == 'PUT') 'Prefer': 'return=representation',
        },
        body,
      );
      final code = response.statusCode;
      if (code == 401 && i == 0) {
        _refreshing ??= _renew(config).whenComplete(() {
          _refreshing = null;
        });
        final session = await _refreshing!;
        if (session['Prefix'] != config['Prefix'] ||
            session['Endpoint'] != base)
          throw Exception('Account changed');
        config.addAll(session);
        continue;
      }
      if (code == 404 && !state && (method == 'GET' || method == 'HEAD'))
        return response;
      if (code >= 500 && i < 2) {
        await Future<void>.delayed(Duration(seconds: 1 << i));
        continue;
      }
      if (code == 409)
        throw Exception('Library changed on another device. Sync again.');
      if (code ~/ 100 != 2)
        throw Exception(
          'Jugni Cloud HTTP $code. Check the project setup and sign-in.',
        );
      if (!state) return response;
      final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      if (rows.isEmpty) {
        if (method == 'GET') return http.Response('', 404);
        throw Exception('Library changed on another device. Sync again.');
      }
      final record = rows.single;
      return http.Response.bytes(
        utf8.encode(jsonEncode(record['library'])),
        200,
        headers: {'etag': '${record['revision']}'},
      );
    } on TimeoutException {
      if (i >= 2 || state && method == 'PUT') rethrow;
    } on http.ClientException {
      if (i >= 2 || state && method == 'PUT') rethrow;
    }
  }
}
