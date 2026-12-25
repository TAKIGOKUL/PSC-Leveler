import 'package:flutter_test/flutter_test.dart';
import 'package:psc_study/models/content.dart';
import 'package:psc_study/reader/reading_doc.dart';
import 'package:psc_study/services/tts_service.dart';
import 'package:psc_study/utils/sentences.dart';
import 'package:psc_study/utils/speech_lang.dart';

void main() {
  group('bilingual read-aloud text', () {
    test('English notes lose bracketed Malayalam terms', () {
      final p = planSpeech('Fundamental Rights (മൗലികാവകാശങ്ങൾ) are in Part III of the Constitution.');
      expect(p.lang, SpeechLang.english);
      expect(p.text, 'Fundamental Rights are in Part III of the Constitution.');
      expect(hasMalayalam(p.text), isFalse);
    });

    test('several brackets, square brackets and brackets before punctuation', () {
      expect(
        stripMalayalam('Marthanda Varma (മാർത്താണ്ഡവർമ്മ) won at Colachel [കുളച്ചൽ] in 1741 (കൊല്ലവർഷം 916).'),
        'Marthanda Varma won at Colachel in 1741.',
      );
      expect(stripMalayalam('The longest river is the Periyar (പെരിയാർ).'), 'The longest river is the Periyar.');
      expect(stripMalayalam('Rivers (നദികൾ), lakes (കായലുകൾ) and hills.'), 'Rivers, lakes and hills.');
    });

    test('a bracket with any Malayalam goes as a whole; other brackets stay', () {
      expect(stripMalayalam('NITI Aayog (replaced the Planning Commission, ആസൂത്രണ കമ്മീഷൻ) in 2015.'),
          'NITI Aayog in 2015.');
      expect(stripMalayalam('Numbers (1, 2) stay.'), 'Numbers (1, 2) stay.');
    });

    test('stray Malayalam words outside brackets are removed', () {
      expect(stripMalayalam('The word സമത്വം means equality.'), 'The word means equality.');
      expect(stripMalayalam('Kerala: കേരളം'), 'Kerala:');
    });

    test('mostly Malayalam sentences go to the Malayalam voice without English glosses', () {
      final q = planSpeech('കേരളത്തിലെ ഏറ്റവും നീളം കൂടിയ നദി ഏത്?');
      expect(q.lang, SpeechLang.malayalam);
      expect(q.text, 'കേരളത്തിലെ ഏറ്റവും നീളം കൂടിയ നദി ഏത്?');
      final o = planSpeech('ശ്രീനാരായണഗുരു (Sree Narayana Guru) അരുവിപ്പുറത്ത് ശിവപ്രതിഷ്ഠ നടത്തിയ വർഷം (1888)?');
      expect(o.lang, SpeechLang.malayalam);
      expect(o.text, 'ശ്രീനാരായണഗുരു അരുവിപ്പുറത്ത് ശിവപ്രതിഷ്ഠ നടത്തിയ വർഷം (1888)?');
    });

    test('the English line of a question stays English', () {
      final p = planSpeech('Which is the longest river in Kerala?');
      expect(p.lang, SpeechLang.english);
      expect(p.text, 'Which is the longest river in Kerala?');
    });

    test('nothing left to say is silent; plain numbers are English', () {
      expect(planSpeech('(പെരിയാർ, Periyar)').isSilent, isTrue);
      expect(planSpeech(' — ').isSilent, isTrue);
      expect(planSpeech('(മലയാളം)').lang, SpeechLang.malayalam);
      expect(planSpeech('').isSilent, isTrue);
      expect(planSpeech('1741.').lang, SpeechLang.english);
      // The text outside brackets decides the language.
      expect(planSpeech('Periyar (പെരിയാർ)').text, 'Periyar');
      expect(planSpeech('പെരിയാർ (Periyar)').text, 'പെരിയാർ');
      expect(planSpeech('Rivers of Kerala (കേരളത്തിലെ നദികൾ)').text, 'Rivers of Kerala');
    });

    test('counting helpers', () {
      expect(isMostlyMalayalam('ഇന്ത്യ (India)'), isTrue);
      expect(isMostlyMalayalam('Kerala has 44 rivers (നദികൾ).'), isFalse);
      expect(isMostlyMalayalam('ശ്രീനാരായണഗുരു (Sree Narayana Guru) ജനിച്ചത്'), isTrue);
      expect(malayalamCount('ഇന്ത്യ'), 6);
      expect(latinCount('India'), 5);
      expect(isMostlyMalayalam('ഭരണഘടന'), isTrue);
      expect(isMostlyMalayalam('Constitution (ഭരണഘടന)'), isFalse);
    });
  });

  group('speech items', () {
    test('prepareSpeech filters text and keeps one item per sentence', () {
      final items = [
        prepareSpeech(const SpeechItem(['The Periyar (പെരിയാർ) is the longest river.'], chars: 44)),
        prepareSpeech(const SpeechItem(['കേരളത്തിലെ ഏറ്റവും നീളം കൂടിയ നദി ഏത്?'], chars: 38)),
        prepareSpeech(const SpeechItem(['(പെരിയാർ, Periyar)'], chars: 18)),
      ];
      expect(items[0].lang, SpeechLang.english);
      expect(items[0].chunks, ['The Periyar is the longest river.']);
      expect(items[0].chunks.any(hasMalayalam), isFalse);
      expect(items[1].lang, SpeechLang.malayalam);
      expect(items[1].chunks.single, 'കേരളത്തിലെ ഏറ്റവും നീളം കൂടിയ നദി ഏത്?');
      expect(items[2].silent, isTrue);
      expect(items[2].chunks, isEmpty);
      // Already prepared items are left alone.
      expect(identical(prepareSpeech(items[0]), items[0]), isTrue);
    });

    test('English speech items from a bilingual topic never carry Malayalam', () {
      final topic = Topic.fromJson({
        'id': 't',
        'title': 'Rivers',
        'sections': [
          {
            'heading': 'Rivers of Kerala (കേരളത്തിലെ നദികൾ)',
            'body': 'Kerala has 44 rivers (നദികൾ). The Periyar (പെരിയാർ) is the longest.\n\n'
                'കേരളത്തിലെ ഏറ്റവും നീളം കൂടിയ നദി ഏത്? പെരിയാർ ആണ്.\n\n'
                '| River | Length |\n|---|---|\n| Periyar (പെരിയാർ) | 244 km |',
          },
        ],
      }, subjectId: 's', exam: 'LDC');
      final doc = ReadingDoc.fromTopic(topic);
      final items = [for (final s in doc.sentences) prepareSpeech(SpeechItem(s.chunks, section: s.section, chars: s.chars))];
      expect(items.length, doc.sentences.length, reason: 'the highlight needs one item per sentence');
      for (final it in items.where((i) => i.lang == SpeechLang.english)) {
        expect(it.chunks.any(hasMalayalam), isFalse, reason: it.chunks.join(' '));
      }
      final ml = items.where((i) => i.lang == SpeechLang.malayalam).toList();
      expect(ml.length, 2, reason: 'the Malayalam paragraph is two sentences');
      expect(items.any((i) => i.chunks.join(' ').contains('Periyar, 244 km')), isTrue);
    });
  });

  test('Malayalam sentences split even though Malayalam has no capitals', () {
    expect(sentencesOf('ഇത് ഒന്നാമത്തെ വാക്യം. ഇത് രണ്ടാമത്തേത്. Third one.'),
        ['ഇത് ഒന്നാമത്തെ വാക്യം.', 'ഇത് രണ്ടാമത്തേത്.', 'Third one.']);
    expect(sentencesOf('Use e.g. a map. ഇത് മലയാളം.'), ['Use e.g. a map.', 'ഇത് മലയാളം.']);
  });
}
