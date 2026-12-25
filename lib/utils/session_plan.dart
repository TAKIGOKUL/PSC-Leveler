import 'dart:math' as math;

import '../config/exams.dart';
import '../models/content.dart';

/// Timed-session sizes the learner can pick.
const sessionSizes = [25, 50, 100];

/// The exam a session runs at: the one most of its questions belong to
/// (ties go to the first seen), or the fallback exam for an empty list.
ExamConfig sessionExam(Iterable<Question> qs) {
  final counts = <String, int>{};
  for (final q in qs) {
    counts[q.exam] = (counts[q.exam] ?? 0) + 1;
  }
  String? best;
  counts.forEach((k, v) {
    if (best == null || v > counts[best]!) best = k;
  });
  return best == null ? Exams.fallback : Exams.byId(best!);
}

/// "0:45", "18:45", "1:15:00".
String formatClock(Duration d) {
  final neg = d.isNegative;
  final s = d.inSeconds.abs();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  final body = h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}' : '$m:${sec.toString().padLeft(2, '0')}';
  return neg ? '−$body' : body;
}

/// PSC net score as text: whole numbers plain, otherwise two decimals
/// ("17", "15.67", "−2.33").
String formatNet(double v) {
  final r = (v * 100).round() / 100;
  final body = r.abs() == r.abs().roundToDouble() ? r.abs().toStringAsFixed(0) : r.abs().toStringAsFixed(2);
  return r < 0 ? '−$body' : body;
}

/// "about 69 min".
String approxMinutes(Duration d) => '${(d.inSeconds / 60).round()} min';

/// Per-question timing state: a countdown from the exam-pace allowance that flips
/// to "over time" (and counts up) once it runs out.
class QuestionClock {
  final int allowanceSeconds;
  int elapsedSeconds;
  bool frozen; // stops once the question is answered

  QuestionClock({int? allowanceSeconds, this.elapsedSeconds = 0, this.frozen = false})
      : allowanceSeconds = allowanceSeconds ?? Exams.fallback.secondsPerQuestion;

  void tick(int seconds) {
    if (!frozen && seconds > 0) elapsedSeconds += seconds;
  }

  bool get overTime => elapsedSeconds >= allowanceSeconds;

  /// Seconds left (counting down), or seconds over (counting up) once over time.
  int get displaySeconds => overTime ? elapsedSeconds - allowanceSeconds : allowanceSeconds - elapsedSeconds;

  /// Ring fill: 1 → 0 while counting down; over time the ring fills again
  /// over one more allowance so movement stays visible.
  double get ringValue {
    if (!overTime) return 1 - elapsedSeconds / allowanceSeconds;
    return ((elapsedSeconds - allowanceSeconds) / allowanceSeconds).clamp(0.0, 1.0);
  }
}

/// Picks the questions of a timed session: due reviews first (up to about a
/// third of the session), then questions not tried yet, then ones missed
/// last time, then the rest; PYQs and practice questions are interleaved and
/// the final list is shuffled.
List<Question> planSession({
  required List<Question> pool,
  required int count,
  required Set<String> dueIds,
  required Map<String, bool> lastResult,
  math.Random? random,
}) {
  final rnd = random ?? math.Random();
  final unique = <String, Question>{for (final q in pool) q.id: q};
  final all = unique.values.toList()..shuffle(rnd);
  final picked = <Question>[];
  final used = <String>{};

  void take(Iterable<Question> from, int max) {
    for (final q in from) {
      if (picked.length >= count || max <= 0) return;
      if (used.add(q.id)) {
        picked.add(q);
        max--;
      }
    }
  }

  final due = all.where((q) => dueIds.contains(q.id)).toList();
  final dueCap = math.max(1, (count / 3).ceil());
  take(due, dueCap);

  List<Question> interleave(Iterable<Question> qs) {
    final pyq = qs.where((q) => q.kind == QKind.pyq).toList();
    final pr = qs.where((q) => q.kind == QKind.practice).toList();
    final out = <Question>[];
    for (var i = 0; i < math.max(pyq.length, pr.length); i++) {
      if (i < pyq.length) out.add(pyq[i]);
      if (i < pr.length) out.add(pr[i]);
    }
    return out;
  }

  final rest = all.where((q) => !used.contains(q.id)).toList();
  take(interleave(rest.where((q) => !lastResult.containsKey(q.id))), count);
  take(interleave(rest.where((q) => lastResult[q.id] == false)), count);
  take(interleave(rest.where((q) => lastResult[q.id] == true)), count);
  take(due, count); // any due ones beyond the cap if still short

  picked.shuffle(rnd);
  return picked;
}
