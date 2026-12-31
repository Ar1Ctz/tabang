import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart'
    show Supabase, OAuthProvider, AuthChangeEvent, GoTrueClientSignInProvider;

import 'auth.dart';

import 'repository.dart';
import 'wire.dart';
import 'tab_session.dart' if (dart.library.js_interop) 'tab_session_web.dart';

class ServiceFailure implements Exception {
  const ServiceFailure(this.message, [this.status = 0]);
  final String message;
  final int status;
}

/// Serializes domain actions, keeping local feedback responsive. Polls are
/// versioned and never replace an edit while its commit is still pending.
class AccountApi {
  static final instance = AccountApi();
  static const endpoint = String.fromEnvironment('TABANG_API');
  static const googleUrl = String.fromEnvironment('SUPABASE_URL');
  static const publicKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const enabled = endpoint != '';
  static const google = enabled && googleUrl != '' && publicKey != '';
  final _repo = TabangRepository.instance;
  final notice = ValueNotifier<String?>(null);
  final saving = ValueNotifier<bool>(false);
  final loading = ValueNotifier<bool>(enabled);
  String? _token;
  int _revision = -1;
  int _generation = 0;
  bool _polling = false;
  Timer? _timer;
  Future<void> _tail = Future.value();
  int _pending = 0;
  bool _googleBusy = false;
  Json? _confirmed;
  Future<Json> _request(String action, Json data, {String? token}) async {
    try {
      final response = await http
          .post(
            Uri.base.resolve('$endpoint/$action'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode(encodeValue(data)),
          )
          .timeout(const Duration(seconds: 50));
      final result = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
      if (response.statusCode != 200) {
        throw ServiceFailure(
          result['error'] ?? 'Please try again.',
          response.statusCode,
        );
      }
      return result;
    } on ServiceFailure {
      rethrow;
    } catch (_) {
      throw const ServiceFailure(
        'Cannot reach TABANG. Check your connection and try again.',
      );
    }
  }

  Future<void> initialize() async {
    try {
      await _initialize();
    } finally {
      loading.value = false;
    }
  }

  Future<void> _initialize() async {
    if (!enabled) return;
    final saved = readSession();
    if (saved != null) {
      try {
        _start(saved, await _request('sync', {}, token: saved));
      } on ServiceFailure catch (e) {
        if (e.status == 401) writeSession(null);
        notice.value = e.message;
      }
    }
    if (google) {
      try {
        await Supabase.initialize(url: googleUrl, publishableKey: publicKey);
        final auth = Supabase.instance.client.auth;
        auth.onAuthStateChange.listen(
          (event) {
            if (event.event == AuthChangeEvent.signedIn &&
                event.session != null) {
              _googleLogin(event.session!.accessToken);
            }
          },
          onError: (Object e) {
            notice.value = 'Google sign-in was interrupted.';
          },
        );
        if (auth.currentSession != null) {
          await _googleLogin(auth.currentSession!.accessToken);
        }
      } catch (_) {
        notice.value = 'Google sign-in is unavailable. Use email to continue.';
      }
    }
  }

  Future<void> googleLogin() async {
    try {
      await Supabase.instance.client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb
            ? Uri.base.resolve('/').toString()
            : 'app.tabang://login-callback/',
      );
    } catch (_) {
      notice.value = 'Could not open Google sign-in.';
    }
  }

  Future<void> _googleLogin(String accessToken) async {
    if (_token != null || _googleBusy || _repo.currentUser != null) return;
    _googleBusy = true;
    try {
      final result = await authenticate('google', {'accessToken': accessToken});
      if (!result.ok) notice.value = result.error;
    } finally {
      _googleBusy = false;
    }
  }

  Future<AuthResult> authenticate(String path, Json fields) async {
    try {
      final result = await _request(path, fields);
      _start(result['token'], result);
      return AuthResult.success(_repo.currentUser!);
    } on ServiceFailure catch (e) {
      return AuthResult.failure(e.message);
    }
  }

  Future<ManagedUserResult> createManaged(Json fields) async {
    final token = _token;
    if (token == null) return ManagedUserResult.failure('Sign in again.');
    try {
      await _tail;
      final data = await _request('managed', fields, token: token);
      if (token != _token) return ManagedUserResult.failure('Sign in again.');
      _apply(data);
      return ManagedUserResult.success(
        _repo.userById(data['created'])!,
        data['password'],
      );
    } on ServiceFailure catch (e) {
      return ManagedUserResult.failure(e.message);
    }
  }

  bool get connected => _token != null;
  void _start(String token, Json data) {
    notice.value = null;
    _token = token;
    writeSession(token);
    _repo.onCommand = _queue;
    _repo.onLogout = _logout;
    _apply(data);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => refresh());
  }

  void _apply(Json data) {
    if (data['data'] == null || data['revision'] < _revision) return;
    _confirmed = data;
    _revision = data['revision'];
    _repo.loadState(data['data'], userId: data['userId']);
  }

  void _logout() {
    final old = _token;
    _token = null;
    _timer?.cancel();
    _generation++;
    _repo.onCommand = null;
    _repo.onLogout = null;
    _revision = -1;
    _confirmed = null;
    _pending = 0;
    saving.value = false;
    notice.value = null;
    writeSession(null);
    if (old != null) {
      unawaited(
        _tail
            .then((_) => _request('logout', {}, token: old))
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
    if (google) {
      unawaited(Supabase.instance.client.auth.signOut().catchError((_) {}));
    }
    _repo.resetDemo();
  }

  Future<void> refresh() async {
    if (_token == null || _pending != 0 || _polling) return;
    final version = _generation;
    _polling = true;
    try {
      final data = await _request('sync', {
        'revision': _revision,
      }, token: _token);
      if (version == _generation && _pending == 0) {
        if (notice.value == 'Connection interrupted. Retrying…') {
          notice.value = null;
        }
        _apply(data);
      }
    } on ServiceFailure catch (e) {
      if (version != _generation) return;
      if (e.status == 401) _repo.signOut();
      notice.value = e.status == 401
          ? e.message
          : 'Connection interrupted. Retrying…';
    } finally {
      _polling = false;
    }
  }

  void _queue(String command, Json args) {
    final token = _token;
    final generation = ++_generation;
    _pending++;
    saving.value = true;
    _tail = _tail.then((_) async {
      // Finish accepted edits before the queued logout invalidates this token.
      try {
        final data = await _request('action', {
          'command': command,
          'args': args,
        }, token: token);
        if (token != _token) return;
        _confirmed = data;
        if (generation == _generation) _apply(data);
      } on ServiceFailure catch (e) {
        if (token != _token) return;
        if (e.status == 401) {
          _repo.signOut();
        } else {
          _revision = -1;
          if (generation == _generation && _confirmed != null) {
            _apply(_confirmed!);
            _revision = -1;
          }
        }
        notice.value = 'Change not confirmed. ${e.message}';
      } finally {
        if (token == _token) {
          _pending--;
          saving.value = _pending > 0;
        }
      }
    });
  }
}
