/// Language handling for read-aloud of bilingual (English + Malayalam) text.
///
/// Notes are English with Malayalam terms in brackets; questions are
/// Malayalam with an English line. Each sentence is spoken in one language:
///  * mostly English: bracketed Malayalam (and any stray Malayalam word) is
///    removed, and the English voice (or the natural voice) reads the rest;
///  * mostly Malayalam script: a Malayalam (ml-IN) system voice reads it,
///    with bracketed English glosses removed; with no such voice it is
///    skipped silently.
/// The natural voice is used for English only and must never be given Malayalam.
library;

enum SpeechLang { english, malayalam, none }

/// What to say for one sentence, and in which language.
class SpeechText {
  final SpeechLang lang;
  final String text;
  const SpeechText(this.lang, this.text);

  static const silent = SpeechText(SpeechLang.none, '');

  bool get isSilent => lang == SpeechLang.none || text.isEmpty;

  @override
  String toString() => 'SpeechText(${lang.name}, "$text")';
}

/// BCP-47 tag used for the Malayalam system voice.
const malayalamLocale = 'ml-IN';

final _mlChar = RegExp(r'[\u0D00-\u0D7F]');
final _mlRun = RegExp(r'[\u0D00-\u0D7F\u200C\u200D]+');
final _latinLetter = RegExp(r'[A-Za-z]');
final _wordish = RegExp(r'[A-Za-z0-9\u0D00-\u0D7F]');

/// True when [s] contains any Malayalam script.
bool hasMalayalam(String s) => _mlChar.hasMatch(s);

/// Number of Malayalam code points (letters, vowel signs, virama, digits).
int malayalamCount(String s) => _mlChar.allMatches(s).length;

/// Number of Latin letters.
int latinCount(String s) => _latinLetter.allMatches(s).length;

final _mlWord = RegExp(r'[\u0D00-\u0D7F\u200C\u200D]+');
final _latinWord = RegExp(r'[A-Za-z]+');
final _bracketed = RegExp(r'[(\[][^()\[\]]*[)\]]');

/// True when [s] is mainly Malayalam: more Malayalam words than English
/// words in the text outside brackets (brackets hold the translation, so
/// "Rivers of Kerala (കേരളത്തിലെ നദികൾ)" is English and
/// "പെരിയാർ (Periyar)" is Malayalam). With nothing outside brackets, all
/// of the text counts. A tie counts as English.
bool isMostlyMalayalam(String s) {
  final outside = s.replaceAll(_bracketed, ' ');
  var ml = _mlWord.allMatches(outside).length, en = _latinWord.allMatches(outside).length;
  if (ml == 0 && en == 0) {
    ml = _mlWord.allMatches(s).length;
    en = _latinWord.allMatches(s).length;
  }
  return ml > en;
}

/// Removes bracketed segments, (…) or […], that contain a character
/// matching [inside] and no character matching [except].
String _dropBrackets(String s, RegExp inside, {RegExp? except}) => s.replaceAllMapped(
      RegExp(r'\s*[(\[]([^()\[\]]*)[)\]]'),
      (m) {
        final body = m[1]!;
        if (!inside.hasMatch(body)) return m[0]!;
        if (except != null && except.hasMatch(body)) return m[0]!;
        return '';
      },
    );

/// Tidies spacing and punctuation left behind after removing words.
String _tidy(String s) {
  var t = s
      .replaceAll(RegExp(r'[(\[]\s*[)\]]'), '') // empty brackets
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r'\s+([,.;:!?…])'), (m) => m[1]!) // space before punctuation
      .replaceAllMapped(RegExp(r'([,;:])(?:\s*[,;:])+'), (m) => m[1]!) // ", ," -> ","
      .replaceAllMapped(RegExp(r'[,;:]\s*([.!?…])'), (m) => m[1]!) // ", ." -> "."
      .trim();
  t = t.replaceFirst(RegExp(r'^[,;:.\-–—\s]+'), '');
  return t.trim();
}

/// English text with all Malayalam removed: bracketed Malayalam segments
/// first (with their brackets), then any stray Malayalam words.
String stripMalayalam(String s) {
  if (!hasMalayalam(s)) return s.trim();
  final t = _dropBrackets(s, _mlChar).replaceAll(_mlRun, ' ');
  return _tidy(t);
}

/// Malayalam text for the Malayalam voice: bracketed segments that hold
/// Latin letters but no Malayalam (English glosses such as "(Periyar)")
/// are removed; numbers in brackets stay.
String stripEnglishGlosses(String s) => _tidy(_dropBrackets(s, _latinLetter, except: _mlChar));

/// Decides how one sentence is spoken. See the library comment.
SpeechText planSpeech(String sentence) {
  final s = sentence.trim();
  if (s.isEmpty) return SpeechText.silent;
  if (!hasMalayalam(s)) return _wordish.hasMatch(s) ? SpeechText(SpeechLang.english, s) : SpeechText.silent;
  if (isMostlyMalayalam(s)) {
    final t = stripEnglishGlosses(s);
    return _wordish.hasMatch(t) ? SpeechText(SpeechLang.malayalam, t) : SpeechText.silent;
  }
  final t = stripMalayalam(s);
  return RegExp(r'[A-Za-z0-9]').hasMatch(t) ? SpeechText(SpeechLang.english, t) : SpeechText.silent;
}
