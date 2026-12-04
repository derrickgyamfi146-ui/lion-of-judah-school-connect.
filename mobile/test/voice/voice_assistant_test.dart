import 'package:flutter_test/flutter_test.dart';
import 'package:lion_of_judah_school_connect/voice/voice_assistant.dart';

void main() {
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
