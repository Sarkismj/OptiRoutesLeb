import 'package:speech_to_text/speech_to_text.dart';

/// Voice search: turns what the user says into text, using the phone's own
/// speech recognition (free, no key). The text is then understood by the
/// same AI search as typed sentences.
class VoiceService {
  final SpeechToText _speech = SpeechToText();

  bool _ready = false;
  List<LocaleName> _locales = [];

  // Set by the screen. (SpeechToText only accepts callbacks once, so the
  // screen can change what happens by changing these.)
  void Function(String status)? onStatus;
  void Function(String error)? onError;

  bool get isListening => _speech.isListening;

  /// Asks for the microphone permission the first time.
  /// False if voice search can't be used on this phone.
  Future<bool> init() async {
    if (_ready) {
      return true;
    }

    _ready = await _speech.initialize(
      onStatus: (status) => onStatus?.call(status),
      onError: (error) => onError?.call(error.errorMsg),
    );

    if (_ready) {
      _locales = await _speech.locales();
    }

    return _ready;
  }

  /// [language] is 'system', 'en', 'ar' or 'fr'.
  String? _localeFor(String language) {
    if (language == 'system') {
      return null;
    }

    // Prefer a Lebanese / US variant, otherwise any variant of the language.
    final preferred = {
      'en': ['en_us', 'en-us'],
      'ar': ['ar_lb', 'ar-lb'],
      'fr': ['fr_fr', 'fr-fr'],
    }[language]!;

    for (final locale in _locales) {
      if (preferred.contains(locale.localeId.toLowerCase())) {
        return locale.localeId;
      }
    }

    for (final locale in _locales) {
      if (locale.localeId.toLowerCase().startsWith(language)) {
        return locale.localeId;
      }
    }

    return null;
  }

  /// Starts listening. [onText] gets the words heard so far, and
  /// isFinal = true when the user stopped talking.
  Future<void> listen({
    required String language,
    required void Function(String text, bool isFinal) onText,
  }) async {
    await _speech.listen(
      onResult: (result) => onText(result.recognizedWords, result.finalResult),
      localeId: _localeFor(language),
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
    );
  }

  Future<void> stop() => _speech.stop();

  Future<void> cancel() => _speech.cancel();
}
