import 'dart:io';

import 'package:psc_study/data/content_loader.dart';
import 'package:psc_study/models/content.dart';

/// A tiny, made-up content set in test/fixtures/content/ so tests don't
/// depend on the real (still growing) subject files. It has two LDC
/// subjects (History with two topics, Geography with one), a syllabus with a
/// third section whose file is missing, and bilingual English + Malayalam text.
const fixtureDir = 'test/fixtures/content';

Future<ContentLibrary> loadFixtureContent() =>
    ContentLoader.load(read: (name) => File('$fixtureDir/$name').readAsString());
