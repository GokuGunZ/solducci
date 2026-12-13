import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Supabase address and public key, shared by every entrypoint of the app.
class SupabaseConfig {
  final String url;
  final String anonKey;

  const SupabaseConfig({required this.url, required this.anonKey});

  /// Where `supabase_flutter` keeps the session in the shared preferences.
  String get sessionStorageKey => 'sb-${Uri.parse(url).host.split('.').first}-auth-token';

  /// Reads dart-define values (production builds), then the local .env file.
  static Future<SupabaseConfig> load() async {
    String? url = const String.fromEnvironment('SUPABASE_URL');
    String? anonKey = const String.fromEnvironment('SUPABASE_ANON_KEY');

    if (url.isEmpty || anonKey.isEmpty) {
      try {
        await dotenv.load(fileName: 'assets/dev/.env');
        url = dotenv.env['SUPABASE_URL'];
        anonKey = dotenv.env['SUPABASE_ANON_KEY'];
      } catch (_) {
        // .env file not found or can't be loaded: reported below
      }
    }

    if (url == null || anonKey == null || url.isEmpty || anonKey.isEmpty) {
      throw Exception(
        'Missing Supabase credentials.\n\n'
        'For local development: Create assets/dev/.env with SUPABASE_URL and SUPABASE_ANON_KEY\n'
        'For production builds: Use --dart-define to pass credentials',
      );
    }
    return SupabaseConfig(url: url, anonKey: anonKey);
  }
}
