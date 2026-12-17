import 'package:web/web.dart' as web;

const _key = 'cb.theme';

// storage can be blocked (private mode), so never let it break the app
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
    // keep the choice for this visit only
  }
}
