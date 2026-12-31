import 'package:web/web.dart' as web;

String? readSession() {
  try {
    return web.window.sessionStorage.getItem('tabang.study');
  } catch (_) {
    return null;
  }
}

void writeSession(String? token) {
  try {
    final storage = web.window.sessionStorage;
    if (token == null) {
      storage.removeItem('tabang.study');
    } else {
      storage.setItem('tabang.study', token);
    }
  } catch (_) {
    /* private browsing may disable session storage */
  }
}
