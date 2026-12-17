class AppConfig {
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://YOUR-PROJECT-ID.supabase.co',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'YOUR-ANON-OR-PUBLISHABLE-KEY',
  );

  static const String authEmailDomain = 'bin-app.local';
  static const double geofenceRadiusMeters = 50.0;
  static const Duration scanCooldown = Duration(hours: 2);
  static const int targetPhotoMaxBytes = 150 * 1024; // ~150 KB
}
