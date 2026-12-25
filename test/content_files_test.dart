import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psc_study/config/exams.dart';
import 'package:psc_study/screens/study_screen.dart' show sectionLongName, sectionShortName;
import 'package:psc_study/widgets/glow.dart';

/// Checks the real index.json and syllabus.json (not the subject files,
/// which are still being written): they parse, list the LDC subjects in
/// order, and every syllabus section points at a subject in the index.
void main() {
  Map<String, dynamic> read(String name) =>
      jsonDecode(File('assets/content/$name').readAsStringSync()) as Map<String, dynamic>;

  test('index.json lists the 16 LDC subject files in syllabus order', () {
    final subjects = (read('index.json')['subjects'] as List).cast<Map<String, dynamic>>();
    expect(subjects.map((s) => s['id']),
        ['his', 'geo', 'eco', 'con', 'kad', 'bio', 'phy', 'che', 'art', 'cmp', 'law', 'cur', 'mat', 'men', 'eng', 'mal']);
    for (final s in subjects) {
      expect(s['exam'], 'LDC');
      expect(s['file'], 'ldc_${s['id']}.json');
      expect((s['title'] as String).isNotEmpty, isTrue);
    }
  });

  test('syllabus.json: LDC sections map to index subjects and add up to 100 marks', () {
    final ids = (read('index.json')['subjects'] as List).map((s) => (s as Map)['id']).toSet();
    final exams = (read('syllabus.json')['exams'] as List).cast<Map<String, dynamic>>();
    expect(exams.map((e) => e['id']), ['LDC']);
    final ldc = exams.single;
    expect(ldc['title'], 'Kerala PSC LDC (Lower Division Clerk)');
    expect(Exams.find(ldc['id'] as String), isNotNull);
    var marks = 0;
    for (final sec in (ldc['sections'] as List).cast<Map<String, dynamic>>()) {
      expect(ids, contains(sec['subjectId']));
      final m = RegExp(r'\((\d+) marks\)$').firstMatch(sec['title'] as String);
      expect(m, isNotNull, reason: sec['title'] as String);
      marks += int.parse(m![1]!);
      expect((sec['points'] as List).isNotEmpty, isTrue);
    }
    expect(marks, Exams.ldc.questions);
  });

  test('every subject and syllabus section gets its own glow, none falls back to slate', () {
    final titles = (read('index.json')['subjects'] as List).map((s) => (s as Map)['title'] as String).toList();
    final glows = {for (final t in titles) subjectLook(t).$1.base};
    expect(glows.length, titles.length, reason: 'distinct glows');
    expect(glows, isNot(contains(Glow.slate.base)));
    final sections = ((read('syllabus.json')['exams'] as List).single['sections'] as List).cast<Map<String, dynamic>>();
    for (var i = 0; i < sections.length; i++) {
      final name = sectionLongName(sections[i]['title'] as String);
      expect(subjectLook(name).$1.base, subjectLook(titles[i]).$1.base, reason: name);
      expect(sectionShortName(sections[i]['title'] as String), sectionShortName(titles[i]));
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