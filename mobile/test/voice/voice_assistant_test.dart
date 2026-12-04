import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/voice/voice_assistant.dart';

void main() {
  group('VoiceSessionOwnership', () {
    test('a stale microphone control cannot release the current session', () {
      final ownership = VoiceSessionOwnership();
      final firstWidget = Object();
      final secondWidget = Object();

      final firstGeneration = ownership.claim(firstWidget);
      expect(ownership.isCurrent(firstWidget, firstGeneration), isTrue);

      final secondGeneration = ownership.claim(secondWidget);
      expect(ownership.owns(secondWidget), isTrue);
      expect(ownership.isCurrent(secondWidget, secondGeneration), isTrue);
      expect(ownership.isCurrent(firstWidget, firstGeneration), isFalse);

      // A disposed first widget cannot stop the second widget's microphone.
      expect(ownership.release(owner: firstWidget), isNull);
      expect(ownership.owns(secondWidget), isTrue);
      expect(ownership.release(owner: secondWidget), same(secondWidget));
      expect(ownership.owns(secondWidget), isFalse);
    });

    test('an old async generation cannot reclaim a newer session', () {
      final ownership = VoiceSessionOwnership();
      final firstWidget = Object();
      final secondWidget = Object();

      final firstGeneration = ownership.claim(firstWidget);
      final secondGeneration = ownership.claim(secondWidget);

      expect(ownership.isCurrent(firstWidget, firstGeneration), isFalse);
      expect(ownership.isCurrent(secondWidget, secondGeneration), isTrue);
      expect(ownership.release(owner: firstWidget), isNull);
      expect(ownership.isCurrent(secondWidget, secondGeneration), isTrue);
    });

    test('an older generation cannot release a newer session from the same owner', () {
      final ownership = VoiceSessionOwnership();
      final widget = Object();

      final firstGeneration = ownership.claim(widget);
      final secondGeneration = ownership.claim(widget);

      expect(ownership.isCurrent(widget, secondGeneration), isTrue);
      expect(
        ownership.release(owner: widget, generation: firstGeneration),
        isNull,
      );
      expect(ownership.isCurrent(widget, secondGeneration), isTrue);
      expect(
        ownership.release(owner: widget, generation: secondGeneration),
        same(widget),
      );
    });

    test('unowned stop can release the active session explicitly', () {
      final ownership = VoiceSessionOwnership();
      final widget = Object();
      ownership.claim(widget);

      expect(ownership.release(), same(widget));
      expect(ownership.owner, isNull);
    });
  });

  group('selectSpeechLocale', () {
    const locales = <VoiceLocale>[
      VoiceLocale(name: 'English United States', localeId: 'en-US'),
      VoiceLocale(name: 'English Ghana', localeId: 'en-GH'),
      VoiceLocale(name: 'Akan Ghana', localeId: 'ak-GH'),
      VoiceLocale(name: 'French France', localeId: 'fr-FR'),
    ];

    test('prefers Ghanaian English when it is installed', () {
      expect(
        selectSpeechLocale(locales, VoiceLanguageChoice.english)?.localeId,
        'en-GH',
      );
    });

    test('selects an installed Akan/Twi recognizer locale', () {
      expect(
        selectSpeechLocale(locales, VoiceLanguageChoice.twi)?.localeId,
        'ak-GH',
      );
    });

    test('uses another installed English locale when Ghanaian English is absent', () {
      expect(
        selectSpeechLocale(
          const [VoiceLocale(name: 'English US', localeId: 'en-US')],
          VoiceLanguageChoice.english,
        )?.localeId,
        'en-US',
      );
    });

    test('does not silently substitute English when Twi is unavailable', () {
      expect(
        selectSpeechLocale(
          const [VoiceLocale(name: 'English US', localeId: 'en-US')],
          VoiceLanguageChoice.twi,
        ),
        isNull,
      );
    });
  });

  group('selectTextToSpeechLocale', () {
    test('prefers Ghanaian English when the phone has it installed', () {
      expect(
        selectTextToSpeechLocale(
          ['en-US', 'en-GH', 'fr-FR'],
          VoiceLanguageChoice.english,
        ),
        'en-GH',
      );
    });

    test('uses a Twi locale only when the phone exposes one', () {
      expect(
        selectTextToSpeechLocale(
          ['en-US', 'ak-GH'],
          VoiceLanguageChoice.twi,
        ),
        'ak-GH',
      );
      expect(
        selectTextToSpeechLocale(
          ['en-US'],
          VoiceLanguageChoice.twi,
        ),
        isNull,
      );
    });

    test('ignores empty language values', () {
      expect(
        selectTextToSpeechLocale(
          ['', '  ', 'en-US'],
          VoiceLanguageChoice.english,
        ),
        'en-US',
      );
    });
  });
}
