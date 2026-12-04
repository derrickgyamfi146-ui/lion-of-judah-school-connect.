import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum VoiceLanguageChoice { english, twi }

extension VoiceLanguageChoiceLabel on VoiceLanguageChoice {
  String get label => switch (this) {
        VoiceLanguageChoice.english => 'English',
        VoiceLanguageChoice.twi => 'Twi',
      };
}

/// A speech locale installed and exposed by the current phone's speech service.
class VoiceLocale {
  const VoiceLocale({required this.name, required this.localeId});

  final String name;
  final String localeId;
}

/// Select an installed locale without pretending that every phone supports Twi.
VoiceLocale? selectSpeechLocale(
  Iterable<VoiceLocale> locales,
  VoiceLanguageChoice language,
) {
  final available = locales.toList(growable: false);
  String normalize(String value) => value.trim().toLowerCase().replaceAll('_', '-');

  if (language == VoiceLanguageChoice.english) {
    for (final locale in available) {
      if (normalize(locale.localeId) == 'en-gh') return locale;
    }
    for (final locale in available) {
      if (normalize(locale.localeId).startsWith('en-') ||
          normalize(locale.localeId) == 'en') {
        return locale;
      }
    }
    return null;
  }

  for (final locale in available) {
    final id = normalize(locale.localeId);
    final name = locale.name.toLowerCase();
    if (id == 'ak-gh' || id == 'ak' || id.startsWith('ak-') ||
        id == 'tw' || id.startsWith('tw-') || name.contains('twi')) {
      return locale;
    }
  }
  return null;
}

/// Select an installed text-to-speech locale. No silent Twi-to-English fallback.
String? selectTextToSpeechLocale(
  Iterable<String> languages,
  VoiceLanguageChoice language,
) {
  final available = languages.toList(growable: false);
  String normalize(String value) => value.trim().toLowerCase().replaceAll('_', '-');

  if (language == VoiceLanguageChoice.english) {
    for (final value in available) {
      if (normalize(value) == 'en-gh') return value;
    }
    for (final value in available) {
      if (normalize(value).startsWith('en-') || normalize(value) == 'en') {
        return value;
      }
    }
    return null;
  }

  for (final value in available) {
    final id = normalize(value);
    if (id == 'ak-gh' || id == 'ak' || id.startsWith('ak-') ||
        id == 'tw' || id.startsWith('tw-')) {
      return value;
    }
  }
  return null;
}

/// Shared phone-native speech service. Speech recognition is short-form
/// dictation; the app sends only the text the user reviews and submits.
class VoiceAssistant {
  VoiceAssistant._();

  static final VoiceAssistant instance = VoiceAssistant._();

  final SpeechToText _speech = SpeechToText();
  final FlutterTts _textToSpeech = FlutterTts();
  final StreamController<bool> _listeningChanges =
      StreamController<bool>.broadcast();

  Future<bool>? _speechInitialization;
  bool _speechAvailable = false;
  int _dictationGeneration = 0;
  Object? _activeDictationOwner;
  int _speechGeneration = 0;
  Object? _activeSpeechOwner;

  Stream<bool> get listeningChanges => _listeningChanges.stream;
  bool get isListening => _speech.isListening;

  Future<bool> _ensureSpeechInitialized() {
    return _speechInitialization ??= _speech.initialize(
      onStatus: (status) {
        _listeningChanges.add(status == 'listening');
      },
      onError: (_) {
        _listeningChanges.add(false);
      },
    ).then((available) {
      _speechAvailable = available;
      return available;
    }).catchError((Object _) {
      _speechAvailable = false;
      return false;
    });
  }

  Future<List<VoiceLocale>> availableSpeechLocales() async {
    if (!await _ensureSpeechInitialized() || !_speechAvailable) {
      return const <VoiceLocale>[];
    }
    try {
      final locales = await _speech.locales();
      return locales
          .map((locale) => VoiceLocale(
                name: locale.name,
                localeId: locale.localeId,
              ))
          .toList(growable: false);
    } catch (_) {
      return const <VoiceLocale>[];
    }
  }

  Future<List<String>> availableTextToSpeechLanguages() async {
    try {
      final languages = await _textToSpeech.getLanguages;
      if (languages is! Iterable) return const <String>[];
      return languages
          .whereType<String>()
          .map((language) => language.trim())
          .where((language) => language.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <String>[];
    }
  }

  bool ownsDictation(Object owner) =>
      identical(owner, _activeDictationOwner);

  Future<bool> startDictation({
    required String localeId,
    required Object owner,
    required void Function(SpeechRecognitionResult result) onResult,
  }) async {
    if (!await _ensureSpeechInitialized() || !_speechAvailable) return false;
    final generation = ++_dictationGeneration;
    _activeDictationOwner = owner;
    try {
      if (_speech.isListening) await _speech.stop();
      if (generation != _dictationGeneration) return false;
      await _speech.listen(
        onResult: (result) {
          if (generation == _dictationGeneration &&
              ownsDictation(owner)) {
            onResult(result);
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 4),
        ),
      );
      final listening = _speech.isListening;
      if (generation == _dictationGeneration) {
        if (!listening) _activeDictationOwner = null;
        _listeningChanges.add(listening);
      }
      return listening;
    } catch (_) {
      if (generation == _dictationGeneration) {
        _activeDictationOwner = null;
        _listeningChanges.add(false);
      }
      return false;
    }
  }

  Future<void> stopDictation({Object? owner}) async {
    if (owner != null && !ownsDictation(owner)) return;
    _dictationGeneration++;
    _activeDictationOwner = null;
    try {
      await _speech.stop();
    } catch (_) {
      // The screen still keeps any words already recognized.
    } finally {
      _listeningChanges.add(false);
    }
  }

  Future<bool> speak(
    String text, {
    required VoiceLanguageChoice language,
    required Object owner,
  }) async {
    final content = text.trim();
    if (content.isEmpty) return false;

    // Each read-aloud control owns its session. Starting another control
    // invalidates the previous session, so a disposed old widget cannot stop
    // speech that now belongs to a different message.
    final generation = ++_speechGeneration;
    _activeSpeechOwner = owner;
    try {
      await _textToSpeech.stop();
      if (generation != _speechGeneration) return false;

      final languages = await availableTextToSpeechLanguages();
      if (generation != _speechGeneration) return false;
      final locale = selectTextToSpeechLocale(languages, language);
      if (locale == null) {
        if (generation == _speechGeneration) _activeSpeechOwner = null;
        return false;
      }

      await _textToSpeech.setLanguage(locale);
      await _textToSpeech.awaitSpeakCompletion(true);
      await _textToSpeech.setSpeechRate(0.42);
      await _textToSpeech.setVolume(1.0);
      if (generation != _speechGeneration) return false;

      final result = await _textToSpeech.speak(content);
      return generation == _speechGeneration &&
          (result == 1 || result == '1');
    } catch (_) {
      return false;
    } finally {
      if (generation == _speechGeneration) _activeSpeechOwner = null;
    }
  }

  Future<void> stopSpeaking({Object? owner}) async {
    if (owner != null && !identical(owner, _activeSpeechOwner)) return;
    _speechGeneration++;
    _activeSpeechOwner = null;
    try {
      await _textToSpeech.stop();
    } catch (_) {
      // Text remains visible; stopping speech is best-effort.
    }
  }
}
