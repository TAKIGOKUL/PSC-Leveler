/// Kerala PSC exams the app knows about: names, paper size, pace and marking.
///
/// The Study tab shows the exams that appear in assets/content/syllabus.json
/// or are named by a subject file; this registry gives each one its short
/// name, full title and paper rules. An exam id that is not listed here still
/// works, with the standard PSC paper (100 questions, 75 minutes, 1/3 off).
library;

class ExamConfig {
  /// Id used in the content files ("LDC", "LGS", "DEG").
  final String id;

  /// Short name for pills, labels and prompts ("LDC", "LGS", "Degree").
  final String shortName;

  /// Full title ("Kerala PSC LDC").
  final String title;

  /// Questions in one paper.
  final int questions;

  /// Minutes for one paper.
  final int minutes;

  /// Marks taken off per wrong answer (skipped questions cost nothing).
  final double negativeMark;

  const ExamConfig({
    required this.id,
    required this.shortName,
    required this.title,
    this.questions = 100,
    this.minutes = 75,
    this.negativeMark = 1 / 3,
  });

  /// Seconds per question at exam pace (LDC: 75 × 60 ÷ 100 = 45 s).
  int get secondsPerQuestion => (minutes * 60 / questions).round();

  /// Whole-session length for [n] questions at exam pace.
  Duration sessionLength(int n) => Duration(seconds: (minutes * 60 * n / questions).round());

  /// PSC net score: one mark per right answer, [negativeMark] off per wrong one.
  double netScore(int correct, int wrong) => correct - wrong * negativeMark;

  /// Negative mark as text, e.g. "1/3".
  String get negativeMarkLabel {
    for (var d = 1; d <= 10; d++) {
      final n = negativeMark * d;
      if ((n - n.round()).abs() < 1e-9) return n.round() == 0 ? '0' : (d == 1 ? '${n.round()}' : '${n.round()}/$d');
    }
    return negativeMark.toStringAsFixed(2);
  }
}

class Exams {
  Exams._();

  static const ldc = ExamConfig(id: 'LDC', shortName: 'LDC', title: 'Kerala PSC LDC');
  static const lgs = ExamConfig(id: 'LGS', shortName: 'LGS', title: 'Kerala PSC LGS');
  static const degree = ExamConfig(id: 'DEG', shortName: 'Degree', title: 'Kerala PSC Degree Level Preliminary');

  /// Every known exam, in display order.
  static const all = [ldc, lgs, degree];

  /// Exam used when nothing names one (empty content, unknown session).
  static const fallback = ldc;

  static ExamConfig? find(String id) {
    for (final e in all) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Config for [id]; an unknown id gets the standard PSC paper under its own name.
  static ExamConfig byId(String id) => find(id) ?? ExamConfig(id: id, shortName: id, title: 'Kerala PSC $id');

  static String shortName(String id) => byId(id).shortName;

  /// Sorts exam ids by registry order; unknown ids keep their order after the known ones.
  static List<String> ordered(Iterable<String> ids) {
    final original = ids.toList();
    int rank(String id) {
      final i = all.indexWhere((e) => e.id == id);
      return i < 0 ? all.length + original.indexOf(id) : i;
    }

    return [...original]..sort((a, b) => rank(a).compareTo(rank(b)));
  }
}
