# PSC Blaster

A calm study app for Kerala PSC exams: LDC (Lower Division Clerk), LGS (Last Grade Servants) and Degree Level Preliminary, each mapped to its official syllabus. Notes are in simple English with the Malayalam terms PSC uses; questions are in Malayalam with an English line. Read-aloud, previous PSC questions, timed sessions at real PSC pace (100 questions in 75 minutes, 1/3 mark off per wrong answer), flashcards, spaced review and progress tracking.

Everything stays on the device: no login, no server.

Built with Flutter for Android, iOS (unsigned) and the web.

## Getting the app

Every push to `main` runs the **Build APK and IPA** workflow. The newest `psc-blaster.apk` and `psc-blaster.ipa` are attached to the latest release on this repository's Releases page, and to the workflow run as the `psc-blaster-apk` and `psc-blaster-ipa` artifacts. The IPA is unsigned: install it with AltStore or Sideloadly.

## Building it yourself

```
flutter pub get
flutter test
flutter build apk --release
flutter build web --release --no-web-resources-cdn
```

The APK lands in `build/app/outputs/flutter-apk/app-release.apk`, the web build in `build/web/`.

## Content

Study material is plain JSON in `assets/content/`:

- `index.json` lists the subject files in load order (several files may share a subject id).
- `ldc_*.json` hold one subject each: topics, notes (Markdown), key points, references, practice questions and previous questions (`year`, `paper`, `source`).
- `syllabus.json` holds the official syllabus per exam (id, title, source PDF, sections with marks).
- `tips.json` holds study tips (`{"tips": [...]}`); an empty list shows no tips.

Exams (short name, questions per paper, minutes, negative mark) are listed in `lib/config/exams.dart`. Exam dates are set by the learner in Settings.

Malayalam text uses the bundled Noto Sans Malayalam font (OFL, see `assets/fonts/licenses/`). Read-aloud speaks English with the English voice and Malayalam with a Malayalam system voice when the device has one; the on-device Kokoro voice (Android) reads English only.
