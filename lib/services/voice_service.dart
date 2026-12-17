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

  /// The locale the phone will really use for [language] ('system', 'en',
  /// 'ar' or 'fr'). Null means "the phone's default language".
  String? localeFor(String language) {
    if (language == 'system') {
      return null;
    }

    final preferred = {
      'en': ['en_us', 'en_gb'],
      'ar': ['ar_lb', 'ar_sa', 'ar_ae', 'ar_eg', 'ar_jo', 'ar_sy'],
      'fr': ['fr_fr', 'fr_lb', 'fr_ca'],
    }[language]!;

    String clean(String id) => id.toLowerCase().replaceAll('-', '_');

    for (final wanted in preferred) {
      for (final locale in _locales) {
        if (clean(locale.localeId) == wanted) {
          return locale.localeId;
        }
      }
    }

    for (final locale in _locales) {
      if (clean(locale.localeId).startsWith('${language}_') ||
          clean(locale.localeId) == language) {
        return locale.localeId;
      }
    }

    // The phone did not list this language. Ask for it anyway: Google speech
    // often still accepts it, and it is better than silently using English.
    return {'en': 'en_US', 'ar': 'ar_SA', 'fr': 'fr_FR'}[language];
  }

  /// True if the phone itself lists a locale for [language].
  bool isInstalled(String language) {
    if (language == 'system') return true;

    return _locales.any((l) {
      final id = l.localeId.toLowerCase().replaceAll('-', '_');
      return id.startsWith('${language}_') || id == language;
    });
  }

  /// Starts listening. [onText] gets the words heard so far, and
  /// isFinal = true when the user stopped talking.
  Future<void> listen({
    required String language,
    required void Function(String text, bool isFinal) onText,
  }) async {
    await _speech.listen(
      onResult: (result) => onText(result.recognizedWords, result.finalResult),
      localeId: localeFor(language),
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
    );
  }

  Future<void> stop() => _speech.stop();

  Future<void> cancel() => _speech.cancel();
}
