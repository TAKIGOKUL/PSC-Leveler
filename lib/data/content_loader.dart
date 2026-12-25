import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../config/exams.dart';
import '../models/content.dart';

/// Reads one content file by name (relative to the content folder).
typedef ContentReader = Future<String> Function(String name);

/// Loads assets/content/index.json, every subject file it lists (merging
/// files that share a subject id, in file order) and syllabus.json.
///
/// Never fails: a missing or broken file adds a line to
/// [ContentLibrary.warnings] and the rest still loads, so the app starts
/// even while some subject files are still being written.
class ContentLoader {
  static const base = 'assets/content/';

  /// [read] replaces the asset bundle (tests pass a fixture folder).
  static Future<ContentLibrary> load({ContentReader? read}) async {
    final reader = read ?? (String name) => rootBundle.loadString('$base$name');
    final warnings = <String>[];
    final subjects = <String, _SubjectBuilder>{};

    Future<String?> readOrWarn(String name) async {
      try {
        return await reader(name);
      } catch (_) {
        warnings.add('Not found: $name');
        return null;
      }
    }

    Map<String, dynamic>? index;
    final indexText = await readOrWarn('index.json');
    if (indexText != null) {
      try {
        index = jsonDecode(indexText) as Map<String, dynamic>;
      } catch (e) {
        warnings.add('Could not read index.json: $e');
      }
    }

    final entries = ((index?['subjects'] as List?) ?? const []).whereType<Map>().toList();
    for (final raw in entries) {
      final entry = raw.cast<String, dynamic>();
      final file = (entry['file'] ?? '').toString();
      if (file.isEmpty) continue;
      final text = await readOrWarn(file);
      if (text == null) continue;
      try {
        final data = jsonDecode(text) as Map<String, dynamic>;
        final id = (entry['id'] ?? data['id'] ?? file).toString();
        final exam = (entry['exam'] ?? data['exam'] ?? Exams.fallback.id).toString();
        final title = (entry['title'] ?? data['title'] ?? id).toString();
        final b = subjects.putIfAbsent(id, () => _SubjectBuilder(id, exam, title));
        final seen = b.topics.map((t) => t.id).toSet();
        for (final t in ((data['topics'] as List?) ?? const []).whereType<Map>()) {
          final topic = Topic.fromJson(t.cast<String, dynamic>(), subjectId: id, exam: b.exam);
          if (topic.id.isEmpty || seen.contains(topic.id)) {
            warnings.add('Skipped duplicate or unnamed topic "${topic.id}" in $file');
            continue;
          }
          seen.add(topic.id);
          b.topics.add(topic);
        }
      } catch (e) {
        warnings.add('Could not read $file: $e');
      }
    }

    final exams = <ExamSyllabus>[];
    final sylText = await readOrWarn('syllabus.json');
    if (sylText != null) {
      try {
        final syl = jsonDecode(sylText) as Map<String, dynamic>;
        for (final e in ((syl['exams'] as List?) ?? const []).whereType<Map>()) {
          final m = e.cast<String, dynamic>();
          exams.add(
            ExamSyllabus(
              (m['id'] ?? '').toString(),
              (m['title'] ?? m['id'] ?? '').toString(),
              (m['source'] ?? '').toString(),
              ((m['sections'] as List?) ?? const []).whereType<Map>().map((s) {
                final sm = s.cast<String, dynamic>();
                final sid = sm['subjectId'];
                return SyllabusSection(
                  (sm['title'] ?? '').toString(),
                  sid == null || sid.toString().isEmpty ? null : sid.toString(),
                  ((sm['points'] as List?) ?? const []).map((p) => p.toString()).toList(),
                  ((sm['alsoSubjectIds'] as List?) ?? const []).map((p) => p.toString()).toList(),
                );
              }).toList(),
            ),
          );
        }
      } catch (e) {
        warnings.add('Could not read syllabus.json: $e');
      }
    }

    return ContentLibrary(
      subjects: subjects.values.map((b) => Subject(id: b.id, exam: b.exam, title: b.title, topics: b.topics)).toList(),
      exams: exams,
      warnings: warnings,
    );
  }
}

class _SubjectBuilder {
  final String id;
  final String exam;
  final String title;
  final List<Topic> topics = [];
  _SubjectBuilder(this.id, this.exam, this.title);
}
