import 'package:flutter_test/flutter_test.dart';
import 'package:psc_study/services/tts_service.dart';

void main() {
  test('only Indian English counts as an en-IN device voice', () {
    expect(TtsService.isIndianEnglish('en-IN'), isTrue);
    expect(TtsService.isIndianEnglish('en_IN'), isTrue);
    expect(TtsService.isIndianEnglish('en-in-x-ena-local'), isTrue);
    expect(TtsService.isIndianEnglish('en-US'), isFalse);
    expect(TtsService.isIndianEnglish('en-GB'), isFalse);
    expect(TtsService.isIndianEnglish('ml-IN'), isFalse);
  });

  test('the first Kokoro chunk is cut short at a comma or a word break', () {
    const short = 'Kerala has 14 districts.';
    expect(TtsService.splitForQuickStart(short), [short]);
    const comma = 'The Travancore kingdom was expanded by Marthanda Varma, who defeated the Dutch at Colachel in 1741 and built a strong army.';
    final p = TtsService.splitForQuickStart(comma);
    expect(p, hasLength(2));
    expect(p.first, endsWith('Varma,'));
    expect('${p.first} ${p.last}', comma);
    final words = TtsService.splitForQuickStart('${'a' * 10} ${List.filled(30, 'word').join(' ')}');
    expect(words, hasLength(2));
    expect(words.first.length, lessThanOrEqualTo(70));
  });
}
