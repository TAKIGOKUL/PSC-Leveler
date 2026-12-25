import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psc_study/config/exams.dart';
import 'package:psc_study/screens/study_screen.dart' show sectionLongName, sectionShortName;
import 'package:psc_study/widgets/glow.dart';

/// Checks the real index.json and syllabus.json (not the subject files,
/// which are checked elsewhere): they parse, list the subjects in
/// order, and every syllabus section points at a subject in the index.
void main() {
  Map<String, dynamic> read(String name) =>
      jsonDecode(File('assets/content/$name').readAsStringSync()) as Map<String, dynamic>;

  test('index.json lists the LDC subjects, then the LGS and Degree subjects', () {
    final subjects = (read('index.json')['subjects'] as List).cast<Map<String, dynamic>>();
    expect(subjects.map((s) => s['id']), [
      'his', 'geo', 'eco', 'con', 'kad', 'bio', 'phy', 'che', 'art', 'cmp', 'law', 'cur', 'mat', 'men', 'eng', 'mal',
      'ker', 'ind', 'gsc', 'civ', 'snt',
    ]);
    const prefix = {'LDC': 'ldc', 'LGS': 'lgs', 'DEG': 'deg'};
    for (final s in subjects) {
      expect(prefix.keys, contains(s['exam']));
      expect(s['file'], '${prefix[s['exam']]}_${s['id']}.json');
      expect(File('assets/content/${s['file']}').existsSync(), isTrue, reason: s['file'] as String);
      expect((s['title'] as String).isNotEmpty, isTrue);
    }
  });

  test('syllabus.json: LDC, LGS and Degree sections map to index subjects and add up to 100 marks', () {
    final ids = (read('index.json')['subjects'] as List).map((s) => (s as Map)['id']).toSet();
    final exams = (read('syllabus.json')['exams'] as List).cast<Map<String, dynamic>>();
    expect(exams.map((e) => e['id']), ['LDC', 'LGS', 'DEG']);
    expect(exams.first['title'], 'Kerala PSC LDC (Lower Division Clerk)');
    for (final exam in exams) {
      final config = Exams.find(exam['id'] as String);
      expect(config, isNotNull);
      var marks = 0;
      for (final sec in (exam['sections'] as List).cast<Map<String, dynamic>>()) {
        expect(ids, contains(sec['subjectId']));
        for (final a in (sec['alsoSubjectIds'] as List? ?? const [])) {
          expect(ids, contains(a));
        }
        final m = RegExp(r'\((\d+) marks\)$').firstMatch(sec['title'] as String);
        expect(m, isNotNull, reason: sec['title'] as String);
        marks += int.parse(m![1]!);
        expect((sec['points'] as List).isNotEmpty, isTrue);
      }
      expect(marks, config!.questions, reason: exam['id'] as String);
    }
  });

  test('every subject and syllabus section gets its own glow, none falls back to slate', () {
    final titles = (read('index.json')['subjects'] as List).map((s) => (s as Map)['title'] as String).toList();
    final glows = {for (final t in titles) subjectLook(t).$1.base};
    expect(glows.length, titles.length, reason: 'distinct glows');
    expect(glows, isNot(contains(Glow.slate.base)));
    final exams = (read('syllabus.json')['exams'] as List).cast<Map<String, dynamic>>();
    final sections = (exams.first['sections'] as List).cast<Map<String, dynamic>>();
    for (var i = 0; i < sections.length; i++) {
      final name = sectionLongName(sections[i]['title'] as String);
      expect(subjectLook(name).$1.base, subjectLook(titles[i]).$1.base, reason: name);
      expect(sectionShortName(sections[i]['title'] as String), sectionShortName(titles[i]));
    }
    for (final exam in exams.skip(1)) {
      for (final sec in (exam['sections'] as List).cast<Map<String, dynamic>>()) {
        final name = sectionLongName(sec['title'] as String);
        expect(subjectLook(name).$1.base, isNot(Glow.slate.base), reason: name);
        expect(sectionShortName(sec['title'] as String).length, lessThanOrEqualTo(20), reason: name);
      }
    }
    expect(sectionShortName('Part I · Kerala Administration and Governance (5 marks)'), 'Kerala Admin');
    expect(sectionShortName('History (ചരിത്രം)'), 'History');
    expect(sectionLongName('Part III · Elementary Mathematics (5 marks)'), 'Elementary Mathematics (5 marks)');
  });

  test('tips.json parses', () {
    expect(read('tips.json')['tips'], isA<List>());
  });

  test('Noto Sans Malayalam is bundled with its licence', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('family: NotoSansMalayalam'));
    expect(File('assets/fonts/NotoSansMalayalam-Regular.ttf').existsSync(), isTrue);
    expect(File('assets/fonts/NotoSansMalayalam-SemiBold.ttf').existsSync(), isTrue);
    expect(File('assets/fonts/licenses/NotoSansMalayalam-OFL.txt').readAsStringSync(), contains('SIL Open Font License'));
  });
}