import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:psc_study/config/exams.dart';
import 'package:psc_study/models/attempt.dart';
import 'package:psc_study/models/content.dart';
import 'package:psc_study/screens/session_screen.dart';
import 'package:psc_study/services/links.dart';
import 'package:psc_study/services/tips_service.dart';
import 'package:psc_study/state/app_state.dart';
import 'package:psc_study/theme.dart';
import 'package:psc_study/ui.dart';
import 'package:psc_study/utils/approach_steps.dart';
import 'package:psc_study/utils/flashcards.dart';
import 'package:psc_study/utils/session_plan.dart';
import 'package:psc_study/utils/spaced_repetition.dart';
import 'package:psc_study/widgets/question_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

Question _q(String id, {QKind kind = QKind.practice, String answer = 'B', String topic = 't1', int? year}) => Question(
      id: id,
      kind: kind,
      type: QType.mcq,
      q: 'Question $id?',
      options: const ['one', 'two', 'three', 'four'],
      answer: answer,
      explanation: 'First find the base case. Then count the calls, e.g. with a recurrence. The answer is 3.5 here.',
      topicId: topic,
      subjectId: 's1',
      exam: 'LDC',
      year: year,
    );

ContentLibrary _library({int questions = 6}) {
  final qs = [for (var i = 0; i < questions; i++) _q('q$i', kind: i.isEven ? QKind.pyq : QKind.practice, year: i.isEven ? 2020 + i : null)];
  final topic = Topic(
    id: 't1',
    title: 'Recursion',
    summary: '',
    syllabusPoints: const [],
    sections: const [],
    keyPoints: const ['Every recursive function needs a base case.', 'Activity selection: sort by finish time.'],
    references: const [],
    practice: qs.where((q) => q.kind == QKind.practice).toList(),
    pyqs: qs.where((q) => q.kind == QKind.pyq).toList(),
    subjectId: 's1',
    exam: 'LDC',
  );
  return ContentLibrary(subjects: [Subject(id: 's1', exam: 'LDC', title: 'Programming', topics: [topic])], exams: const []);
}

void main() {
  group('spaced repetition', () {
    final t0 = DateTime(2026, 12, 1, 10);

    test('a miss is due after 1 day, then 3, 7 and 14 days, then graduates', () {
      var it = applyReview(null, id: 'q', correct: false, at: t0)!;
      expect(it.due, DateTime(2026, 12, 2));
      expect(it.isDue(DateTime(2026, 12, 1, 23)), isFalse);
      expect(it.isDue(DateTime(2026, 12, 2, 0, 1)), isTrue);

      var at = DateTime(2026, 12, 2, 9);
      it = applyReview(it, id: 'q', correct: true, at: at)!;
      expect(it.due, DateTime(2026, 12, 5));
      at = DateTime(2026, 12, 5, 9);
      it = applyReview(it, id: 'q', correct: true, at: at)!;
      expect(it.due, DateTime(2026, 12, 12));
      at = DateTime(2026, 12, 12, 9);
      it = applyReview(it, id: 'q', correct: true, at: at)!;
      expect(it.due, DateTime(2026, 12, 26));
      expect(applyReview(it, id: 'q', correct: true, at: DateTime(2026, 12, 26, 9)), isNull);
    });

    test('a wrong review resets to 1 day; early correct answers do not count', () {
      var it = applyReview(null, id: 'q', correct: false, at: t0)!;
      it = applyReview(it, id: 'q', correct: true, at: DateTime(2026, 12, 2, 8))!; // due 5th
      final early = applyReview(it, id: 'q', correct: true, at: DateTime(2026, 12, 3));
      expect(identical(early, it), isTrue);
      it = applyReview(it, id: 'q', correct: false, at: DateTime(2026, 12, 3, 20))!;
      expect(it.stage, 0);
      expect(it.due, DateTime(2026, 12, 4));
      expect(it.lapses, 2);
    });

    test('a correct answer never adds an item', () {
      expect(applyReview(null, id: 'q', correct: true, at: t0), isNull);
    });

    test('json round trip', () {
      final it = applyReview(null, id: 'kp:t:1', correct: false, at: t0)!;
      final back = ReviewItem.fromJson(it.toJson());
      expect(back.id, it.id);
      expect(back.due, it.due);
      expect(back.stage, 0);
    });
  });

  group('PSC pace and marking', () {
    test('LDC: 45 s per question; 25 q ≈ 19 min, 50 q ≈ 38 min, 100 q = 75 min', () {
      const ldc = Exams.ldc;
      expect(ldc.questions, 100);
      expect(ldc.minutes, 75);
      expect(ldc.secondsPerQuestion, 45);
      expect(formatClock(Duration(seconds: ldc.secondsPerQuestion)), '0:45');
      expect(formatClock(ldc.sessionLength(25)), '18:45');
      expect(approxMinutes(ldc.sessionLength(25)), '19 min');
      expect(ldc.sessionLength(50).inMinutes, 37);
      expect(ldc.sessionLength(100).inMinutes, 75);
      expect(formatClock(ldc.sessionLength(100)), '1:15:00');
      expect(sessionSizes, [25, 50, 100]);
    });

    test('registry: three exams with short names and titles; unknown ids still work', () {
      expect(Exams.all.map((e) => e.shortName), ['LDC', 'LGS', 'Degree']);
      expect(Exams.byId('DEG').title, 'Kerala PSC Degree Level Preliminary');
      expect(Exams.byId('LGS').title, 'Kerala PSC LGS');
      expect(Exams.byId('XYZ').shortName, 'XYZ');
      expect(Exams.byId('XYZ').secondsPerQuestion, 45);
      expect(Exams.ordered(['DEG', 'X', 'LDC']), ['LDC', 'DEG', 'X']);
    });

    test('net score: one mark per right answer, a third off per wrong one, skips cost nothing', () {
      const ldc = Exams.ldc;
      expect(ldc.negativeMarkLabel, '1/3');
      expect(ldc.netScore(20, 0), 20);
      expect(ldc.netScore(20, 3), closeTo(19, 1e-9));
      expect(formatNet(ldc.netScore(17, 4)), '15.67');
      expect(formatNet(ldc.netScore(0, 7)), '−2.33');
      expect(formatNet(ldc.netScore(18, 6)), '16');
    });

    test('the session exam is the one most questions belong to', () {
      expect(sessionExam([_q('a'), _q('b')]).id, 'LDC');
      expect(sessionExam(const []).id, Exams.fallback.id);
    });

    test('question clock turns over time and counts up; answering freezes it', () {
      final c = QuestionClock(allowanceSeconds: 45);
      expect(QuestionClock().allowanceSeconds, 45);
      c.tick(30);
      expect(c.overTime, isFalse);
      expect(c.displaySeconds, 15);
      expect(c.ringValue, closeTo(1 - 30 / 45, 1e-9));
      c.tick(15);
      expect(c.overTime, isTrue);
      expect(c.displaySeconds, 0);
      c.tick(10);
      expect(c.displaySeconds, 10);
      c.frozen = true;
      c.tick(30);
      expect(c.elapsedSeconds, 55);
    });
  });

  test('PYQ labels use the paper, or the exam short name and year', () {
    Question pyq({String? paper, int? year}) => Question.fromJson(
          {'q': 'x', 'options': ['a', 'b'], 'answer': 'A', 'year': ?year, 'paper': ?paper},
          kind: QKind.pyq,
          topicId: 't',
          subjectId: 's',
          exam: 'LDC',
        );
    expect(pyq(paper: 'LDC Kollam 2017', year: 2017).pyqLabel, 'LDC Kollam 2017 · MCQ');
    expect(pyq(paper: 'LDC Kollam', year: 2017).pyqLabel, 'LDC Kollam 2017 · MCQ');
    expect(pyq(year: 2021).pyqLabel, 'LDC 2021 · MCQ');
    expect(pyq().pyqLabel, 'LDC · MCQ');
    expect(pyq(paper: '  ').paper, isNull);
  });

  test('settings keep exam dates per exam, with no default date', () {
    final s = Settings();
    expect(s.examDates, isEmpty);
    s.examDates['LDC'] = DateTime(2027, 3, 6);
    s.selectedExam = 'LDC';
    final back = Settings.fromJson(s.toJson());
    expect(back.examDates, {'LDC': DateTime(2027, 3, 6)});
    expect(back.examDates.containsKey('LGS'), isFalse);
    expect(back.selectedExam, 'LDC');
    expect(Settings.fromJson({'examDates': {'LGS': 'not a date'}}).examDates, isEmpty);
  });

  test('nearest exam with a date ahead, for the "other exam" line', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final app = AppState(_library(), prefs);
    final today = DateTime.now();
    expect(app.daysToExamFor('LDC'), isNull);
    expect(app.nearestExam(), isNull);
    app.setExamDate('LDC', today.add(const Duration(days: 30)));
    app.setExamDate('LGS', today.add(const Duration(days: 10)));
    app.setExamDate('DEG', today.subtract(const Duration(days: 3)));
    expect(app.daysToExamFor('LDC'), 30);
    expect(app.nearestExam(), ('LGS', 10));
    expect(app.nearestExam(except: 'LGS'), ('LDC', 30));
    expect(app.nearestExam(examIds: ['DEG']), isNull, reason: 'a date that has passed is not ahead');
    app.setExamDate('LGS', null);
    expect(app.examDateFor('LGS'), isNull);

  });

  test('session plan puts due reviews in, has no duplicates and keeps the count', () {
    final pool = [for (var i = 0; i < 40; i++) _q('q$i', kind: i.isEven ? QKind.pyq : QKind.practice)];
    final due = {'q3', 'q7', 'q11'};
    final plan = planSession(pool: pool, count: 25, dueIds: due, lastResult: const {}, random: math.Random(1));
    expect(plan.length, 25);
    expect(plan.map((q) => q.id).toSet().length, 25);
    expect(plan.map((q) => q.id).toSet().containsAll(due), isTrue);
    final small = planSession(pool: pool.take(5).toList(), count: 20, dueIds: const {}, lastResult: const {});
    expect(small.length, 5);
  });

  test('key point prompts come from the first clause', () {
    expect(keyPointPrompt('Activity selection: sort by finish time and keep picking.'), 'Activity selection: …');
    expect(keyPointPrompt('A static local variable is initialised only once and keeps its value.'), 'A static local variable is …');
    expect(keyPointPrompt('C always passes arguments by value; use pointers to change the caller.'), 'C always passes arguments by value; …');
    expect(keyPointPrompt('With lower bounds, use (i − Lr) and (j − Lc) in place of i and j.'), 'With lower bounds, …');
  });

  test('sentences and approach steps', () {
    expect(splitSentences('Use e.g. a heap. It costs 3.5 units. Done!'), ['Use e.g. a heap.', 'It costs 3.5 units.', 'Done!']);
    expect(approachSteps('1. Find n.\n2. Count calls.\n3. Add one.'), ['Find n.', 'Count calls.', 'Add one.']);
    expect(approachSteps(_q('x').explanation), [
      'First find the base case.',
      'Then count the calls, e.g. with a recurrence. The answer is 3.5 here.',
    ]);
    expect(shortExplanation('One. Two. Three.', maxChars: 8), 'One.');
  });

  test('google AI mode asks for the answer, then a reusable approach', () {
    final url = googleAiModeUrl(_q('x', kind: QKind.pyq, year: 2024));
    expect(url, startsWith('https://www.google.com/search?udm=50&q='));
    final q = Uri.parse(url).queryParameters['q']!;
    expect(q, startsWith('Kerala PSC LDC question: Question x?'));
    expect(q, contains('Options: (A) one'));
    expect(q, contains('First give the correct answer. Then explain the general step-by-step approach for this type of problem'));
    expect(q, contains('numbers or variables change, and the common traps.'));
  });

  test('attempt keeps the over-time flag', () {
    final a = Attempt(
      id: '1',
      at: DateTime(2026),
      questionId: 'q',
      topicId: 't',
      subjectId: 's',
      exam: 'LDC',
      kind: QKind.pyq,
      correct: false,
      userAnswer: 'A',
      overTime: true,
    );
    expect(Attempt.fromJson(a.toJson()).overTime, isTrue);
    expect(Attempt.fromJson({...a.toJson()}..remove('ot')).overTime, isFalse);
  });

  test('tips rotate and credit the person generically', () {
    TipsService.debugSetTips(const [
      Tip(text: 'Solve old papers twice.', who: 'A. Nair', detail: 'Rank 3, LDC Kollam 2024', source: 'https://example.org/a'),
      Tip(text: 'Revise daily.'),
    ]);
    final a = TipsService.next()!;
    final b = TipsService.next()!;
    expect(a.text, 'Solve old papers twice.');
    expect(a.credit, 'A. Nair, Rank 3, LDC Kollam 2024');
    expect(const Tip(text: 't', who: 'B', rank: 'Rank 1', paper: 'LGS', year: 2023).credit, 'B, Rank 1, LGS 2023');
    expect(Tip.fromJson({'text': 't', 'who': 'C', 'detail': 'PSC coach'}).credit, 'C, PSC coach');
    expect(a.hasSource, isTrue);
    expect(b.credit, isEmpty);
    expect(TipsService.next()!.text, a.text);
  });

  group('practice store', () {
    test('wrong answers enter the review queue, flashcard results feed it, reset clears it', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final lib = _library();
      final app = AppState(lib, prefs);
      final store = app.practice;
      app.recordAttempt(lib.question('q0')!, correct: false, userAnswer: 'A');
      app.recordAttempt(lib.question('q1')!, correct: true, userAnswer: 'B');
      expect(store.inQueue('q0'), isTrue);
      expect(store.inQueue('q1'), isFalse);
      expect(store.dueQuestions(), isEmpty);
      final tomorrow = DateTime.now().add(const Duration(days: 1, hours: 1));
      expect(store.dueQuestions(now: tomorrow).map((q) => q.id), ['q0']);
      expect(store.dueQuestions(topicId: 'other', now: tomorrow), isEmpty);

      final kp = keyPointCards(lib.topic('t1')!).first.id;
      store.recordCardResult(kp, correct: false);
      expect(store.dueCardIds(tomorrow), [kp]);
      store.setMastered(kp, true);
      expect(store.isMastered(kp), isTrue);

      await store.saveNow();
      final again = AppState(lib, prefs).practice;
      expect(again.inQueue('q0'), isTrue);
      expect(again.isMastered(kp), isTrue);

      await app.resetProgress();
      expect(store.queue, isEmpty);
      expect(store.isMastered(kp), isFalse);
    });
  });

  testWidgets('timed session: ring runs down from 0:45, flags over time, shows the net score', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final lib = _library(questions: 2);
    final app = AppState(lib, prefs);
    await tester.pumpWidget(AppScope(
      state: app,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const SessionScreen(questionIds: ['q0', 'q1'])),
    ));
    await tester.pump();
    expect(find.text('0:45'), findsOneWidget);
    expect(find.text('Question 1 of 2'), findsOneWidget);
    expect(find.textContaining('0:45 per question'), findsOneWidget);
    for (var i = 0; i < 49; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('Over time'), findsOneWidget);
    expect(find.text('+0:04'), findsOneWidget);

    // Picking an option submits it: there is no Check button.
    expect(find.widgetWithText(FilledButton, 'Check'), findsNothing);
    await tester.tap(find.text('two').first);
    await tester.pump();
    expect(app.attempts.single.overTime, isTrue);
    expect(app.attempts.single.correct, isTrue);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Finish').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Finish').last);
    await tester.pumpAndSettle();
    expect(find.text('Session complete'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget); // over-time count
    expect(find.text('PSC net score'), findsOneWidget);
    expect(find.textContaining('1 right − 0 wrong × 1/3'), findsOneWidget);
    expect(find.textContaining('took longer than the LDC pace of 0:45 a question'), findsOneWidget);
    expect(app.practice.sessions.single.correct, 1);
    expect(app.practice.sessions.single.exam, 'LDC');
    expect(app.practice.sessions.single.netScore, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a question with several right options waits for Check', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final app = AppState(_library(), await SharedPreferences.getInstance());
    const q = Question(
      id: 'm1',
      kind: QKind.practice,
      type: QType.msq,
      q: 'Pick two',
      options: ['one', 'two', 'three'],
      answer: 'A,B',
      explanation: '',
      topicId: 't1',
      subjectId: 's1',
      exam: 'LDC',
    );
    await tester.pumpWidget(AppScope(
      state: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(body: SingleChildScrollView(child: QuestionCard(question: q))),
      ),
    ));
    await tester.tap(find.text('one'));
    await tester.pump();
    await tester.tap(find.text('two'));
    await tester.pump();
    expect(app.attempts, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Check'));
    await tester.pump();
    expect(app.attempts.single.correct, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
