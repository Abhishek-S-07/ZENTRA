import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import '../pranacare_l10n.dart';

/// Safe wrapper around `flutter_tts` for 5-language Read Aloud support.
///
/// Handles missing regional voice packs and Chrome web restrictions gracefully
/// without crashing.
class TtsService {
  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;

  Future<void> _ensureInit() async {
    if (_initialized) return;
    try {
      await _tts.setSpeechRate(kIsWeb ? 0.9 : 0.48);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      _initialized = true;
    } catch (_) {
      // Ignore init errors on unsupported platforms
    }
  }

  /// Speaks [text] in the locale matching [langCode].
  /// Returns `true` if speech started, `false` if unavailable on this device.
  Future<bool> speak(String text, String langCode) async {
    if (text.trim().isEmpty) return false;
    try {
      await _ensureInit();
      await _tts.stop();

      final locale = PranaCareL10n.ttsLocales[langCode] ?? 'en-IN';
      try {
        final dynamic available = await _tts.isLanguageAvailable(locale);
        if (available == true || available == 1) {
          await _tts.setLanguage(locale);
        } else {
          await _tts.setLanguage('en-IN');
        }
      } catch (_) {
        // On web or some devices isLanguageAvailable may throw; try setLanguage directly
        try {
          await _tts.setLanguage(locale);
        } catch (_) {}
      }

      await _tts.speak(text);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
