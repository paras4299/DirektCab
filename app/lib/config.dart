/// Settings given at build time, for example:
/// flutter build apk --dart-define-from-file=config.json
abstract final class Config {
  static const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'https://direktcab.in');
  static const build = int.fromEnvironment('BUILD', defaultValue: 1);

  // Firebase, for push messages. Leave empty to run without push.
  static const firebaseKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
  static const firebaseSender = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const firebaseProject = String.fromEnvironment('FIREBASE_PROJECT_ID');
}
