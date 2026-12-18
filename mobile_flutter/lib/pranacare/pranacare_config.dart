/// Central configuration for the PranaCare mobile app.
///
/// To connect to Members 3 & 4's laptop server over a local hotspot,
/// update [defaultBaseUrl] and [defaultWsUrl] below.
class PranaCareConfig {
  PranaCareConfig._();

  /// Base HTTP URL for the FastAPI backend (update with laptop hotspot IP).
  static const String defaultBaseUrl = 'http://192.168.43.100:8000';

  /// WebSocket URL for live blood replenishment & consent alerts.
  static const String defaultWsUrl = 'ws://192.168.43.100:8000/ws/alerts';

  /// Short network timeout so offline fallback triggers quickly without hanging.
  static const Duration apiTimeout = Duration(seconds: 3);

  /// Upload timeout for document multipart requests.
  static const Duration uploadTimeout = Duration(seconds: 3);

  /// When true, the app seamlessly falls back to local demo data if offline.
  static const bool useMockFallback = true;

  /// Maximum allowed upload file size (5 MB).
  static const int maxUploadBytes = 5 * 1024 * 1024;

  /// Default seeded ABHA ID for the hackathon demo.
  static const String defaultAbhaId = '91-4820-1194-3302';

  /// Sandbox OTP shown in the demo snackbar (no real SMS is sent).
  static const String demoSandboxOtp = '123456';
}
