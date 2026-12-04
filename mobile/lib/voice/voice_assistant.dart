import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum VoiceLanguageChoice { english, twi }

/// A resource session belongs to the widget that explicitly started it.
/// Generation numbers prevent an older async start/stop from taking control
/// back after a newer widget has claimed the resource.
class VoiceSessionOwnership {
  Object? _owner;
  int _generation = 0;

  Object? get owner => _owner;

  int claim(Object owner) {
    _owner = owner;
    return ++_generation;
  }

  bool owns(Object owner) => identical(_owner, owner);

  bool isCurrent(Object owner, int generation) =>
      identical(_owner, owner) && generation == _generation;

  Object? release({Object? owner, int? generation}) {
    if (owner != null && !owns(owner)) return null;
    if (generation != null && generation != _generation) return null;
    final released = _owner;
    _owner = null;
    _generation++;
    return released;
  }
}

class VoiceListeningEvent {
  const VoiceListeningEvent({
    required this.owner,
    required this.isListening,
  });

  final Object owner;
  final bool isListening;
}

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
  final StreamController<VoiceListeningEvent> _listeningChanges =
      StreamController<VoiceListeningEvent>.broadcast();
  final VoiceSessionOwnership _dictationOwnership = VoiceSessionOwnership();
  final VoiceSessionOwnership _speechOwnership = VoiceSessionOwnership();

  Future<bool>? _speechInitialization;
  bool _speechAvailable = false;
  int _dictationRequestGeneration = 0;

  Stream<VoiceListeningEvent> get listeningChanges => _listeningChanges.stream;
  bool get isListening => _speech.isListening;
  bool ownsDictation(Object owner) => _dictationOwnership.owns(owner);

  Future<bool> _ensureSpeechInitialized() {
    return _speechInitialization ??= _speech.initialize(
      onStatus: (status) {
        final owner = _dictationOwnership.owner;
        if (owner == null) return;
        final listening = status == 'listening';
        if (!listening) _dictationOwnership.release(owner: owner);
        _listeningChanges.add(
          VoiceListeningEvent(owner: owner, isListening: listening),
        );
      },
      onError: (_) {
        final owner = _dictationOwnership.release();
        if (owner != null) {
          _listeningChanges.add(
            VoiceListeningEvent(owner: owner, isListening: false),
          );
        }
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

  Future<bool> startDictation({
    required String localeId,
    required Object owner,
    required void Function(SpeechRecognitionResult result) onResult,
  }) async {
    // Claim the request before any asynchronous initialization. This lets a
    // newer tap or widget disposal cancel an older start that is still waiting
    // for the phone's speech service to initialize.
    final requestGeneration = ++_dictationRequestGeneration;
    final previousOwner = _dictationOwnership.release();
    if (previousOwner != null) {
      _listeningChanges.add(
        VoiceListeningEvent(owner: previousOwner, isListening: false),
      );
    }
    final generation = _dictationOwnership.claim(owner);

    if (!await _ensureSpeechInitialized() || !_speechAvailable) {
      final releasedOwner = _dictationOwnership.release(
        owner: owner,
        generation: generation,
      );
      if (releasedOwner != null) {
        _listeningChanges.add(
          VoiceListeningEvent(owner: releasedOwner, isListening: false),
        );
      }
      return false;
    }
    if (requestGeneration != _dictationRequestGeneration ||
        !_dictationOwnership.isCurrent(owner, generation)) {
      return false;
    }

    try {
      if (_speech.isListening) await _speech.stop();
      if (requestGeneration != _dictationRequestGeneration ||
          !_dictationOwnership.isCurrent(owner, generation)) {
        return false;
      }
      await _speech.listen(
        onResult: (result) {
          if (_dictationOwnership.isCurrent(owner, generation)) {
            onResult(result);
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 4),
        ),
      );
      if (!_dictationOwnership.isCurrent(owner, generation)) return false;
      final listening = _speech.isListening;
      if (!listening) {
        _dictationOwnership.release(owner: owner, generation: generation);
      }
      _listeningChanges.add(
        VoiceListeningEvent(owner: owner, isListening: listening),
      );
      return listening;
    } catch (_) {
      final releasedOwner = _dictationOwnership.release(
        owner: owner,
        generation: generation,
      );
      if (releasedOwner != null) {
        _listeningChanges.add(
          VoiceListeningEvent(owner: releasedOwner, isListening: false),
        );
      }
      return false;
    }
  }

  Future<void> stopDictation({Object? owner}) async {
    // A stale widget must not cancel a newer owner's pending initialization.
    if (owner != null && !_dictationOwnership.owns(owner)) return;
    _dictationRequestGeneration++;
    final releasedOwner = _dictationOwnership.release(owner: owner);
    if (releasedOwner == null) return;
    _listeningChanges.add(
      VoiceListeningEvent(owner: releasedOwner, isListening: false),
    );
    try {
      await _speech.stop();
    } catch (_) {
      // The screen still keeps any words already recognized.
    }
  }

  Future<bool> speak(
    String text, {
    required VoiceLanguageChoice language,
    required Object owner,
  }) async {
    final content = text.trim();
    if (content.isEmpty) return false;
    final generation = _speechOwnership.claim(owner);

    try {
      await _textToSpeech.stop();
      if (!_speechOwnership.isCurrent(owner, generation)) return false;

      final languages = await availableTextToSpeechLanguages();
      if (!_speechOwnership.isCurrent(owner, generation)) return false;
      final locale = selectTextToSpeechLocale(languages, language);
      if (locale == null) return false;

      await _textToSpeech.setLanguage(locale);
      if (!_speechOwnership.isCurrent(owner, generation)) return false;
      await _textToSpeech.awaitSpeakCompletion(true);
      await _textToSpeech.setSpeechRate(0.42);
      await _textToSpeech.setVolume(1.0);
      if (!_speechOwnership.isCurrent(owner, generation)) return false;
      final result = await _textToSpeech.speak(content);
      return _speechOwnership.isCurrent(owner, generation) &&
          (result == 1 || result == '1');
    } catch (_) {
      return false;
    } finally {
      _speechOwnership.release(owner: owner, generation: generation);
    }
  }

  Future<void> stopSpeaking({Object? owner}) async {
    final releasedOwner = _speechOwnership.release(owner: owner);
    if (releasedOwner == null) return;
    try {
      await _textToSpeech.stop();
    } catch (_) {
      // Text remains visible; stopping speech is best-effort.
    }
  }
}
