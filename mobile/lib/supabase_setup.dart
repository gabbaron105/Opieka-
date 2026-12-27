import 'package:supabase_flutter/supabase_flutter.dart';

// Defaults point to local Supabase; this key is public, not a secret.
// Other environments: flutter run --dart-define=SUPABASE_URL=...
const _url = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'http://127.0.0.1:54321',
);
const _publishableKey = String.fromEnvironment(
  'SUPABASE_PUBLISHABLE_KEY',
  defaultValue: 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
);

Future<SupabaseClient> startSupabase() async {
  await Supabase.initialize(url: _url, publishableKey: _publishableKey);
  return Supabase.instance.client;
}

Future<SupabaseClient>? _background;

/// For notification buttons: uses the saved session, without timers or links.
/// The isolate may handle several presses, but Supabase starts only once in it.
Future<SupabaseClient> supabaseInBackground() => _background ??= () async {
  await Supabase.initialize(
    url: _url,
    publishableKey: _publishableKey,
    authOptions: const FlutterAuthClientOptions(
      autoRefreshToken: false,
      detectSessionInUri: false,
    ),
  );
  return Supabase.instance.client;
}();
