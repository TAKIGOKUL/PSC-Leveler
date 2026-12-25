# PSC Blaster

A calm study app for Kerala PSC exams: LDC (Lower Division Clerk), LGS (Last Grade Servants) and Degree Level Preliminary, each mapped to its official syllabus. Notes are in simple English with the Malayalam terms PSC uses; questions are in Malayalam with an English line. Read-aloud, previous PSC questions, timed sessions at real PSC pace (100 questions in 75 minutes, 1/3 mark off per wrong answer), flashcards, spaced review and progress tracking.

Everything stays on the device: no login, no server.

Built with Flutter for Android, iOS (unsigned) and the web.

## Getting the app

The newest `psc-blaster.apk` is on this repository's Releases page. Every APK from build 10 on is signed with the same key, so each one installs over the last.

For iPhone, run the **Build IPA** workflow by hand from the Actions tab and download `psc-blaster-ipa` from the run. It is unsigned: install it with AltStore or Sideloadly.

## Releasing

Commit on `main`, then run this instead of `git push`:

```
./tool/release.sh
```

It runs the tests, builds the APK, checks it has the permanent key, uploads it, then pushes `main` and publishes the release. If any step fails, nothing after it happens. It needs the key in `~/keystores/psc-blaster/`, which is only on the owner's laptop. Never commit the key.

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

Malayalam text uses the bundled Noto Sans Malayalam font (OFL, see `assets/fonts/licenses/`). Read-aloud speaks English with the English voice and Malayalam with a Malayalam system voice when the device has one; the on-device natural voice (Android) reads English only. That voice is [Supertonic 3](https://huggingface.co/Supertone/supertonic-3) by Supertone Inc., run with sherpa-onnx and downloaded once on the phone. Its speech is computer-generated.
