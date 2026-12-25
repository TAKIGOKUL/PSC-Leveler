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
}
