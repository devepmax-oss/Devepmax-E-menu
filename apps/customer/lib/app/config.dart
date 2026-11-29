/// Configuración en tiempo de compilación.
///
/// Cada restaurante publica su propia app apuntando a su servidor:
///   flutter run --dart-define=API_BASE_URL=https://api.mirestaurante.com/api/v1
/// En el emulador de Android, la PC es 10.0.2.2:
///   flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:3000/api/v1
class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:3000/api/v1',
  );
}
