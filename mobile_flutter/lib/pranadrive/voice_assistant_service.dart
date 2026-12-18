import 'voice_assistant.dart';

/// App-facing voice service. Keeps speech and TTS lifecycle in one reusable API.
class VoiceAssistantService extends VoiceAssistant {
  static const _helpGreetings = <String, String>{
    'en-IN': 'How can I help you?',
    'ta-IN': 'நான் உங்களுக்கு எப்படி உதவலாம்?',
    'te-IN': 'నేను మీకు ఎలా సహాయం చేయగలను?',
    'ml-IN': 'ഞാൻ നിങ്ങളെ എങ്ങനെ സഹായിക്കണം?',
    'kn-IN': 'ನಾನು ನಿಮಗೆ ಹೇಗೆ ಸಹಾಯ ಮಾಡಲಿ?',
  };

  Future<void> greetHowCanIHelp(String languageCode) => speakInLanguage(
    _helpGreetings[languageCode] ?? _helpGreetings['en-IN']!,
    languageCode,
  );
}
