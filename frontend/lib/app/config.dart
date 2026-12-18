// Read run-time settings from --dart-define-from-file at build time.
// Only public values belong here because the publishable key is visible in the browser.
abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8000',
  );
  static const localDemo = bool.fromEnvironment('DEMO_MODE');
  static const demoAccountsJson = String.fromEnvironment('DEMO_ACCOUNTS');

  static void validateDemo({
    bool enabled = localDemo,
    String authUrl = supabaseUrl,
    String backendUrl = apiBaseUrl,
  }) {
    if (!enabled) return;
    if (authUrl != 'http://127.0.0.1:54321' ||
        backendUrl != 'http://127.0.0.1:8000') {
      throw StateError(
        'Local demo requires the expected numeric loopback addresses.',
      );
    }
  }

  static bool get isComplete =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
