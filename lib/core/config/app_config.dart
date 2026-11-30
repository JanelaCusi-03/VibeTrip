/// Configuración de entorno inyectada en compilación con `--dart-define`.
///
/// ```bash
/// flutter run --dart-define=SUPABASE_URL=https://xyz.supabase.co \
///             --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_... ///             --dart-define=GOOGLE_WEB_CLIENT_ID=123-abc.apps.googleusercontent.com
/// ```
///
/// Sin estas variables la app funciona en **modo local**: usa los datos
/// semilla de `assets/seed/places.json` y guarda la telemetría solo en el
/// dispositivo.
abstract final class AppConfig {
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Client ID OAuth de tipo **Web** de Google Cloud (E7). Es público: no
  /// es un secreto, igual que la publishable key.
  static const String googleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  /// El inicio de sesión con Google necesita Supabase y el Client ID web.
  static bool get isGoogleSignInConfigured =>
      isSupabaseConfigured && googleWebClientId.isNotEmpty;
}
