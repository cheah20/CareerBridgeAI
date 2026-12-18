import 'package:web/web.dart' as web;

const _key = 'cb.theme';

// Private mode can block storage, so return null and use the default.
String? readTheme() {
  try {
    return web.window.localStorage.getItem(_key);
  } catch (_) {
    return null;
  }
}

void saveTheme(String value) {
  try {
    web.window.localStorage.setItem(_key, value);
  } catch (_) {
    // Keep the choice for this visit only if storage is blocked.
  }
}
