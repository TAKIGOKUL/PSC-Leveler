import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psc_study/data/content_loader.dart';

void main() {
  test('real content loads with no warnings and unique question ids', () async {
    final lib = await ContentLoader.load(read: (name) => File('assets/content/$name').readAsString());
    expect(lib.warnings, isEmpty, reason: lib.warnings.join('\n'));
    final ids = lib.allQuestions.map((q) => q.id).toList();
    expect(ids.toSet().length, ids.length);
    // ignore: avoid_print
    print('subjects ${lib.subjects.length}, topics ${lib.allTopics.length}, questions ${ids.length}, exams ${lib.examIds}');
  });
}
