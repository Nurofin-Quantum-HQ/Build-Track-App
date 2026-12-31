class ApiConfig {
  ApiConfig._();
  static const String environment = String.fromEnvironment(
    'ENV',
    defaultValue: 'development',
  );
  /// Live API by default. Local testing only:
  /// `flutter run --dart-define=API_BASE_URL=http://localhost:5001/api`
  static const String _override = String.fromEnvironment('API_BASE_URL');
  static String get baseUrl {
    if (_override.isNotEmpty) return _override;
    return 'https://buildtrack-api.nurofin.com/api';
    //return 'http://localhost:5001/api';
  }

  /// Web OAuth 2.0 Client ID shared with the backend (`GOOGLE_CLIENT_ID`).
  /// Used by `google_sign_in` to obtain an ID token whose `aud` matches the server.
  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue:
        '715728014325-olt9thj00o98pp6pi7g0rl4lsgc17snv.apps.googleusercontent.com',
  );
}
