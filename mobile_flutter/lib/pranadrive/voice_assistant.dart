import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:vibration/vibration.dart';

import 'translations.dart';

class VoiceAssistant {
  VoiceAssistant() {
    unawaited(_prepareVoices());
  }

  final FlutterTts _tts = FlutterTts();
  final SpeechToText _speech = SpeechToText();
  final Map<String, Map<String, String>> _voicesByLocale = {};
  bool _ready = false;

  Future<void> _prepareVoices() async {
    try {
      await _tts.setSpeechRate(0.46);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
      final voices = await _tts.getVoices;
      if (voices is List) {
        for (final locale in PranaTranslations.languages.keys) {
          final matches =
              voices.whereType<Map>().where((voice) {
                final voiceLocale = '${voice['locale'] ?? ''}'.toLowerCase();
                return voiceLocale == locale.toLowerCase();
              }).toList()..sort((a, b) {
                final aScore = _voiceScore(a);
                final bScore = _voiceScore(b);
                return bScore.compareTo(aScore);
              });
          if (matches.isNotEmpty) {
            _voicesByLocale[locale] = Map<String, String>.from(
              matches.first.map((key, value) => MapEntry('$key', '$value')),
            );
          }
        }
      }
      await _tts.setLanguage('en-IN');
      final englishVoice = _voicesByLocale['en-IN'];
      if (englishVoice != null) await _tts.setVoice(englishVoice);
      _ready = true;
    } on MissingPluginException {
      _ready = false;
    } on PlatformException {
      _ready = false;
    }
  }

  int _voiceScore(Map voice) {
    final name = '${voice['name'] ?? ''}'.toLowerCase();
    final quality = int.tryParse('${voice['quality'] ?? ''}') ?? 0;
    final network = voice['network_required'] == true ? 1 : 0;
    final natural = name.contains('neural') || name.contains('natural') ? 3 : 0;
    return quality * 2 + network + natural;
  }

  Future<void> speakInLanguage(
    String phrase,
    String languageCode, {
    bool urgent = false,
  }) async {
    try {
      if (urgent) await _tts.stop();
      await _tts.setLanguage(languageCode);
      final voice = _voicesByLocale[languageCode];
      if (voice != null) await _tts.setVoice(voice);
      await _tts.speak(phrase);
    } on MissingPluginException {
      _ready = false;
    } on PlatformException {
      _ready = false;
    }
  }

  Future<bool> listen(
    void Function(String command) onCommand, {
    void Function(bool listening)? onListeningChanged,
  }) async {
    try {
      final available = await _speech.initialize(
        onError: (_) => _ready = false,
        onStatus: (status) {
          onListeningChanged?.call(status == 'listening');
        },
      );
      if (!available) return false;
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          listenFor: Duration(seconds: 8),
          pauseFor: Duration(seconds: 3),
        ),
        onResult: (result) {
          if (!result.finalResult) return;
          final words = result.recognizedWords.toLowerCase();
          if (words.contains('road blocked') ||
              words.contains('change route')) {
            onCommand('blocked');
          } else if (words.contains('repeat')) {
            onCommand('repeat');
          } else if (words.contains('open map')) {
            onCommand('map');
          }
        },
      );
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopListening() async {
    try {
      await _speech.stop();
    } on MissingPluginException {
      _ready = false;
    } on PlatformException {
      _ready = false;
    }
  }

  Future<void> announceRouteChange(
    String phrase, {
    required String languageCode,
  }) async {
    await Future.wait([
      speakInLanguage(phrase, languageCode, urgent: true),
      _vibrate(),
    ]);
  }

  Future<void> _vibrate() async {
    try {
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(duration: 500);
      }
    } on MissingPluginException {
      _ready = false;
    } on PlatformException {
      _ready = false;
    }
  }

  Future<void> stop() async {
    try {
      await _speech.stop();
      await _tts.stop();
    } on MissingPluginException {
      _ready = false;
    } on PlatformException {
      _ready = false;
      _ready = false;
    }
  }

  bool get isReady => _ready;
}
