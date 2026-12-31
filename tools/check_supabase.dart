// Server-side only. Never import the app, start the server, or load study data:
// normal server startup seeds the database when revision == 0.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

const _usage = '''
TABANG Supabase preflight (read-only)
1. In a NEW disposable hosted project run server/supabase.sql, then
   tools/check_supabase.sql in SQL Editor. Do not start TABANG first.
2. Run: dart tools/check_supabase.dart --live
   Enter the project URL and both keys at the local prompts, not in chat.
Without --live nothing is sent. This does not configure the app.''';

// These checks only catch mix-ups before sending a credential. Supabase, not
// this local inspection of the token's claims, validates it on the server.
bool _matches(String token, String ref, String role) {
  final parts = token.split('.');
  if (parts.length != 3 ||
      parts.any((part) => !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(part))) {
    return false;
  }
  try {
    final bytes = base64Url.decode(base64Url.normalize(parts[1]));
    final claims = jsonDecode(utf8.decode(bytes));
    return claims is Map && claims['ref'] == ref && claims['role'] == role;
  } on FormatException {
    return false;
  }
}

/// Returns a safe diagnostic on failure, or null on success. Do not include
/// response bodies, credentials, project identifiers or transport errors here.
Future<String?> checkSupabase({
  required http.Client client,
  required String url,
  required String serverKey,
  required String publicKey,
}) async {
  final ref = RegExp(r'^https://([a-z0-9]{20})\.supabase\.co/?$')
      .firstMatch(url)
      ?.group(1);
  if (ref == null) {
    return 'Use the hosted project URL https://<project-ref>.supabase.co.';
  }
  if (!_matches(serverKey, ref, 'service_role')) {
    return 'Use the matching legacy service_role JWT required by the Dart server.';
  }
  final publishable = RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$')
      .hasMatch(publicKey);
  if (!publishable && !_matches(publicKey, ref, 'anon')) {
    return 'Use the matching anon JWT or publishable key for the public check.';
  }

  // Test the snapshot column by filtering on the empty setup value. Never
  // select it: a misdirected check must not download a populated study.
  final uri = Uri.https('$ref.supabase.co', '/rest/v1/tabang_study', {
    'select': 'id,revision',
    'id': 'eq.1',
    'revision': 'eq.0',
    'payload': 'eq.{}',
  });
  Future<http.Response> get(String key, {required bool bearer}) async {
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['apikey'] = key;
    if (bearer) request.headers['Authorization'] = 'Bearer $key';
    return http.Response.fromStream(await client.send(request));
  }

  const timeout = Duration(seconds: 15);
  try {
    final server = await get(serverKey, bearer: true).timeout(timeout);
    if (server.statusCode == 401 || server.statusCode == 403) {
      return 'Server access denied. Check the key, Data API and SQL grants.';
    }
    if (server.statusCode != 200) {
      return 'Study lookup failed (HTTP ${server.statusCode}). Check the Data API and server/supabase.sql.';
    }
    final rows = jsonDecode(server.body);
    if (rows is! List ||
        rows.length != 1 ||
        rows.single is! Map ||
        rows.single['id'] != 1 ||
        rows.single['revision'] != 0) {
      return 'Expected one empty setup row. Use a new disposable project; do not reset a study.';
    }

    final anon = await get(publicKey, bearer: !publishable).timeout(timeout);
    // A missing/invalid API key must not be mistaken for a database denial.
    if (anon.statusCode == 200) {
      return 'Unexpected public read access. Review the table grants and RLS.';
    }
    if (anon.statusCode == 401 || anon.statusCode == 403) {
      final error = jsonDecode(anon.body);
      if (error is Map && error['code'] == '42501') return null;
    }
    return 'Public access denial not confirmed (HTTP ${anon.statusCode}). Check the public key and SQL grants.';
  } on TimeoutException {
    return 'Request timed out. Check project availability and connectivity.';
  } on FormatException {
    return 'Unexpected Data API response. Check project availability and keys.';
  } on Exception {
    return 'Connection failed. Check network, TLS and project availability.';
  }
}

String _prompt(String label, {bool hidden = false}) {
  // A Windows character device can report hasTerminal without supporting
  // echo control. Do not invite the user to paste a key until echo is off.
  final echo = stdin.echoMode;
  try {
    if (hidden) stdin.echoMode = false;
    stdout.write('$label: ');
    final value = stdin.readLineSync();
    if (value == null) throw const StdinException('Input closed');
    return value.trim();
  } finally {
    if (hidden) {
      stdin.echoMode = echo;
      stdout.writeln();
    }
  }
}

Future<void> main(List<String> args) async {
  if (args.length != 1 || args.single != '--live') {
    stdout.writeln(_usage);
    if (args.isNotEmpty && !(args.length == 1 && args.single == '--help')) {
      exitCode = 64;
    }
    return;
  }
  if (!stdin.hasTerminal) {
    stderr.writeln(
      'Use an interactive terminal. Do not pipe or pass keys as arguments.',
    );
    exitCode = 64;
    return;
  }
  stdout.writeln('Disposable project only. Keys are hidden and not saved.');
  final client = http.Client();
  try {
    final failure = await checkSupabase(
      client: client,
      url: _prompt('Project URL'),
      serverKey: _prompt('Server service_role JWT', hidden: true),
      publicKey: _prompt('Public anon JWT or publishable key', hidden: true),
    );
    if (failure != null) {
      stderr.writeln('FAIL: $failure');
      exitCode = 1;
      return;
    }
    stdout.writeln(
      'PASS: server read succeeded on the empty row; anonymous read denied. No writes sent.',
    );
  } on StdinException {
    stderr.writeln('Use an interactive terminal with hidden input support.');
    exitCode = 64;
  } on Exception {
    stderr.writeln('FAIL: could not complete the check.');
    exitCode = 1;
  } finally {
    client.close();
  }
}
