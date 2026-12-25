import '../config/exams.dart';
import '../state/app_state.dart';
import '../ui.dart';

/// Opens the date picker for [examId] and saves the chosen date.
/// Returns true when a date was picked.
Future<bool> pickExamDate(BuildContext context, String examId) async {
  final app = AppScope.read(context);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final first = DateTime(now.year - 1);
  final last = DateTime(now.year + 3, 12, 31);
  var initial = app.examDateFor(examId) ?? today.add(const Duration(days: 90));
  if (initial.isBefore(first)) initial = first;
  if (initial.isAfter(last)) initial = last;
  final picked = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: first,
    lastDate: last,
    helpText: '${Exams.byId(examId).title} date',
  );
  if (picked == null) return false;
  app.setExamDate(examId, picked);
  return true;
}

/// Exam ids that get a date row in Settings: registry exams that appear in
/// syllabus.json, in registry order; if none do, every exam the content names.
List<String> datedExamIds(AppState app) {
  final inSyllabus = app.content.exams.map((e) => e.id).toSet();
  final ids = [for (final e in Exams.all) if (inSyllabus.contains(e.id)) e.id];
  return ids.isNotEmpty ? ids : Exams.ordered(app.content.examIds);
}
