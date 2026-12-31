import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../tools/check_supabase.dart' show checkSupabase;

const _ref = 'abcdefghijklmnopqrst';
const _url = 'https://$_ref.supabase.co';

// Only the claims used for the local mix-up guard; no signed credential.
String _fixture(String role, {String ref = _ref}) {
  final claims = jsonEncode({'ref': ref, 'role': role});
  final payload = base64Url.encode(utf8.encode(claims)).replaceAll('=', '');
  return 'fixture.$payload.unsigned';
}

void main() {
  final server = _fixture('service_role');
  final anon = _fixture('anon');
  const empty = '[{"id":1,"revision":0}]';
  const denied = '{"code":"42501"}';
  late List<http.Request> requests;
  setUp(() => requests = []);

  Future<String?> run({
    String url = _url,
    String? serverKey,
    String? publicKey,
    String serverBody = empty,
    int serverStatus = 200,
    String anonBody = denied,
    int anonStatus = 401,
    Exception? error,
  }) async {
    final client = MockClient((request) async {
      requests.add(request);
      if (error != null) throw error;
      return requests.length == 1
          ? http.Response(serverBody, serverStatus)
          : http.Response(anonBody, anonStatus);
    });
    addTearDown(client.close);
    return checkSupabase(
      client: client,
      url: url,
      serverKey: serverKey ?? server,
      publicKey: publicKey ?? anon,
    );
  }

  test(
    'reads only metadata and verifies a database permission denial',
    () async {
      expect(await run(url: '$_url/'), isNull);
      expect(requests, hasLength(2));
      for (final request in requests) {
        expect(request.method, 'GET');
        expect(request.body, isEmpty);
        expect(request.followRedirects, isFalse);
        expect(request.url.origin, _url);
        expect(request.url.path, '/rest/v1/tabang_study');
        expect(request.url.queryParameters, {
          'select': 'id,revision',
          'id': 'eq.1',
          'revision': 'eq.0',
          'payload': 'eq.{}',
        });
      }
      expect(requests.first.headers['apikey'], server);
      expect(requests.first.headers['Authorization'], 'Bearer $server');
      expect(requests.last.headers['apikey'], anon);
      expect(requests.last.headers['Authorization'], 'Bearer $anon');
    },
  );

  test('publishable keys are not bearer tokens', () async {
    expect(
      await run(publicKey: 'sb_publishable_fixture', anonStatus: 403),
      isNull,
    );
    expect(requests.last.headers['apikey'], 'sb_publishable_fixture');
    expect(requests.last.headers.containsKey('Authorization'), isFalse);
  });

  test('unsafe destinations never receive a request', () async {
    for (final url in [
      '',
      'http://$_ref.supabase.co',
      '$_url.example.org',
      '$_url@other.test',
      '$_url:8080',
      '$_url/rest/v1',
      '$_url?x=y',
      '$_url#fragment',
    ]) {
      expect(await run(url: url), isNotNull);
    }
    expect(requests, isEmpty);
  });

  test(
    'rejects missing, swapped, malformed or mismatched keys locally',
    () async {
      for (final key in [
        '',
        anon,
        'bad.x.invalid',
        _fixture('service_role', ref: 'different'),
      ]) {
        expect(await run(serverKey: key), isNotNull);
      }
      for (final key in [
        '',
        server,
        'sb_secret_fixture',
        _fixture('anon', ref: 'different'),
      ]) {
        expect(await run(publicKey: key), isNotNull);
      }
      expect(requests, isEmpty);
    },
  );

  test(
    'refuses missing, populated, malformed or duplicated setup rows',
    () async {
      for (final body in [
        '[]',
        '[{"id":1,"revision":2}]',
        '[{}]',
        '[1,2]',
        'not JSON',
      ]) {
        requests.clear();
        expect(await run(serverBody: body), isNotNull);
        expect(requests, hasLength(1));
      }
    },
  );

  test('stops on redirect, bad credentials or unavailable table', () async {
    for (final status in [302, 401, 403, 404, 503]) {
      requests.clear();
      final failure = await run(serverStatus: status, serverBody: server);
      expect(failure, isNotNull);
      expect(failure, isNot(contains(server)));
      expect(requests, hasLength(1));
    }
  });

  test('public access or a rejected API key is not a valid denial', () async {
    for (final (status, body) in [
      (200, empty),
      (200, '[]'),
      (401, '{"message":"Invalid API key"}'),
      (403, '{"code":"other"}'),
      (404, denied),
      (401, 'bad JSON'),
    ]) {
      requests.clear();
      expect(await run(anonStatus: status, anonBody: body), isNotNull);
    }
  });

  test('never reflects transport details in failure messages', () async {
    for (final error in [
      TimeoutException(server),
      http.ClientException(server),
    ]) {
      final failure = await run(error: error);
      expect(failure, isNotNull);
      expect(failure, isNot(contains(server)));
    }
  });
}
