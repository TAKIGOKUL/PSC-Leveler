import '../config/exams.dart';
import '../models/content.dart';
import '../services/links.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../ui.dart';
import '../widgets/accuracy_chart.dart' show shortDate;
import '../widgets/common.dart';
import '../widgets/exam_date.dart';
import '../widgets/glow.dart';
import '../widgets/practice_widgets.dart' show TipLine;
import 'reader_screen.dart';
import 'review_screen.dart';
import 'saved_screen.dart';

/// Study tab, laid out top to bottom:
///   header · exam switch · overview card (countdown, progress, week, next
///   topic) · review due · subjects (one accordion row per syllabus section,
///   opening to its topics and official points) · study tip.
class StudyScreen extends StatefulWidget {
  const StudyScreen({super.key});

  @override
  State<StudyScreen> createState() => _StudyScreenState();
}

class _StudyScreenState extends State<StudyScreen> {
  /// Sections the user opened or closed, per exam; null means "default".
  final Map<String, Set<int>> _open = {};

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final ids = app.content.examIds;
    final exam = app.selectedExam;
    final width = MediaQuery.sizeOf(context).width;
    final twoCol = width >= 1080;
    final pad = pagePadding(context);

    final overview = [
      const _Header(),
      const SizedBox(height: Space.xl),
      // One exam needs no switch; two or three share the row.
      if (ids.length > 1) ...[
        PillToggle<String>(
          items: [for (final id in ids) (id, examShortName(id))],
          value: exam,
          onChanged: app.selectExam,
        ),
        const SizedBox(height: Space.l),
      ],
      _Overview(examId: exam),
      const _ReviewDue(),
    ];
    final subjects = [
      _SubjectsHeader(examId: exam),
      _Subjects(
        examId: exam,
        open: _open[exam],
        onChanged: (set) => setState(() => _open[exam] = set),
      ),
      if (app.content.warnings.isNotEmpty) ...[
        const SizedBox(height: Space.l),
        Text('Some content could not be loaded. See Settings for details.',
            style: TextStyle(color: AppColors.of(context).muted, fontSize: 13)),
      ],
    ];
    const tip = [SizedBox(height: Space.xl), TipLine()];

    final Widget content;
    if (twoCol) {
      content = CenteredColumn(
        maxWidth: 1120,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 380,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...overview, ...tip]),
            ),
            const SizedBox(width: 40),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 58),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: subjects),
              ),
            ),
          ],
        ),
      );
    } else {
      content = CenteredColumn(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...overview, ...subjects, ...tip],
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: pad.copyWith(top: Space.l, bottom: pageEndSpace(context)),
          children: [content],
        ),
      ),
    );
  }
}

/// Greeting, page title and the saved button.
class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final h = DateTime.now().hour;
    final greeting = h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
    return Row(
      children: [
        Image.asset('assets/brand/pb-icon.png', width: 46, height: 46, semanticLabel: 'PSC Blaster'),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(greeting, style: TextStyle(fontSize: 14, color: c.muted)),
              const SizedBox(height: 2),
              Text('Study', style: TextStyle(fontSize: 28, height: 1.15, fontWeight: FontWeight.w600, letterSpacing: -0.6, color: Theme.of(context).colorScheme.onSurface)),
            ],
          ),
        ),
        RingIconButton(
          icon: Icons.bookmarks_outlined,
          tooltip: 'Saved highlights and bookmarks',
          onPressed: () => Navigator.of(context).push(SavedScreen.route()),
        ),
      ],
    );
  }
}

/// The hero: a notched card in the palette's main colour with the days to the
/// chosen exam, syllabus progress as a tick bar, and Start or Continue in the
/// cut-out corner.
class _Overview extends StatelessWidget {
  final String examId;
  const _Overview({required this.examId});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final c = AppColors.of(context);
    final on = scheme.onPrimary;
    final soft = on.withValues(alpha: 0.75);
    final id = examId;
    final cfg = Exams.byId(id);
    final date = app.examDateFor(id);
    final days = app.daysToExamFor(id);
    final other = app.nearestExam(examIds: app.content.examIds, except: id);
    final t = nextTopic(app, examId);
    final started = t != null && app.secondsRead(t.id) > 0;
    var read = 0, total = 0;
    for (final s in app.content.subjectsForExam(examId)) {
      final (r, n) = app.subjectProgress(s);
      read += r;
      total += n;
    }
    final minutes = ((app.dailySeconds[AppState.dayKey(DateTime.now())] ?? 0) / 60).round();
    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color.lerp(scheme.primary, c.warm, 0.38)!, scheme.primary],
    );

    final body = Stack(
      children: [
        Positioned(
          right: -10,
          top: -6,
          width: 170,
          height: 150,
          child: SubjectArt(Motif.hourglass, color: on, centre: const Offset(0.6, 0.45)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                label: date == null ? '${cfg.title}, no exam date' : '${cfg.title}, change exam date',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => pickExamDate(context, id),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 120),
                    child: Text(date == null ? cfg.title : '${cfg.title} · ${shortDate(date)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: soft, letterSpacing: 0.2)),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              if (days == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => pickExamDate(context, id),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: on,
                        side: BorderSide(color: on.withValues(alpha: 0.55)),
                        shape: squircle(Radii.control),
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const Icon(Icons.event_rounded, size: 18),
                      label: const Text('Set exam date'),
                    ),
                  ),
                )
              else
                Semantics(
                  label: days >= 0 ? '${plural(days, 'day')} to ${cfg.shortName}' : '${cfg.shortName} date passed',
                  excludeSemantics: true,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${days < 0 ? 0 : days}',
                          style: TextStyle(
                              fontSize: 64,
                              height: 0.95,
                              fontWeight: FontWeight.w600,
                              color: on,
                              letterSpacing: -2.5,
                              fontFeatures: const [FontFeature.tabularFigures()])),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(days < 0 ? 'date passed' : (days == 1 ? 'day left' : 'days left'),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: soft)),
                        ),
                      ),
                    ],
                  ),
                ),
              if (other != null) ...[
                const SizedBox(height: 4),
                Text('${Exams.shortName(other.$1)} in ${plural(other.$2, 'day')}', style: TextStyle(fontSize: 12.5, color: soft)),
              ],
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: _Stat(value: '$read/$total', unit: 'topics read', color: on)),
                  _Stat(value: '$minutes', unit: 'min today', color: on, end: true),
                ],
              ),
              const SizedBox(height: 8),
              TickBar(value: total == 0 ? 0 : read / total, height: 22, color: on),
              const SizedBox(height: 14),
              Padding(
                padding: EdgeInsets.only(right: t == null ? 0 : 128, bottom: 16),
                child: t == null
                    ? Text('Every topic with notes is read', style: TextStyle(fontSize: 14, color: soft))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(started ? 'Continue' : 'Up next', style: TextStyle(fontSize: 12, color: soft)),
                          Text(t.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: on)),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );

    if (t == null) {
      return Material(
        shape: squircle(Radii.card),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(decoration: BoxDecoration(gradient: gradient), child: body),
      );
    }
    return NotchedCard(
      color: scheme.primary,
      gradient: gradient,
      notch: 124,
      notchHeight: 56,
      action: FilledButton(
        onPressed: () => Navigator.of(context).push(ReaderScreen.route(t.id)),
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: on,
          padding: EdgeInsets.zero,
          shape: squircle(Radii.control + 2),
          textStyle: const TextStyle(fontFamily: sansFont, fontSize: 15, fontWeight: FontWeight.w600),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(started ? 'Continue' : 'Start'),
              const SizedBox(width: 4),
              const Icon(Icons.arrow_forward_rounded, size: 18),
            ]),
          ),
        ),
      ),
      child: body,
    );
  }
}

class _Stat extends StatelessWidget {
  final String value, unit;
  final Color color;
  final bool end;
  const _Stat({required this.value, required this.unit, required this.color, this.end = false});

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(text: value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
          TextSpan(text: ' $unit', style: TextStyle(fontSize: 12.5, color: color.withValues(alpha: 0.75))),
        ]),
        textAlign: end ? TextAlign.end : TextAlign.start,
      );
}

/// Review-due row, only when something is due.
class _ReviewDue extends StatelessWidget {
  const _ReviewDue();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: app.practice,
      builder: (context, _) {
        final due = app.practice.dueCount;
        if (due == 0) return const SizedBox.shrink();
        final c = AppColors.of(context);
        return Padding(
          padding: const EdgeInsets.only(top: Space.m),
          child: GroupCard(children: [
            RowTile(
              leading: IconBadge(icon: Icons.event_repeat_rounded, color: c.cool),
              title: 'Review due',
              subtitle: '${plural(due, 'question')} coming back today',
              trailing: Icon(Icons.chevron_right_rounded, size: 20, color: c.muted),
              onTap: () => Navigator.of(context).push(ReviewScreen.route()),
            ),
          ]),
        );
      },
    );
  }
}

/// "Subjects" heading with the official syllabus PDF on the right.
class _SubjectsHeader extends StatelessWidget {
  final String examId;
  const _SubjectsHeader({required this.examId});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = AppColors.of(context);
    final syl = app.content.exam(examId);
    var read = 0, total = 0;
    for (final s in app.content.subjectsForExam(examId)) {
      final (r, n) = app.subjectProgress(s);
      read += r;
      total += n;
    }
    return SectionLabel(
      'Subjects',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (total > 0)
          Text('$read/$total read', style: TextStyle(fontSize: 12.5, color: c.muted, fontFeatures: const [FontFeature.tabularFigures()])),
        if (syl != null && syl.source.isNotEmpty) IconButton(
              tooltip: 'Official syllabus PDF',
              visualDensity: VisualDensity.compact,
              onPressed: () => openExternal(context, syl.source),
              icon: Icon(Icons.picture_as_pdf_outlined, size: 20, color: c.muted),
            ),
      ]),
    );
  }
}

/// One entry of the subjects list: a syllabus section (or a subject with no
/// syllabus section) with its notes and official points.
class _Entry {
  final String title;
  final List<Subject> subjects;
  final List<String> points;
  const _Entry(this.title, this.subjects, this.points);
}

/// Every syllabus section of the exam as one card of accordion rows.
class _Subjects extends StatelessWidget {
  final String examId;
  final Set<int>? open;
  final ValueChanged<Set<int>> onChanged;
  const _Subjects({required this.examId, required this.open, required this.onChanged});

  List<_Entry> _entries(AppState app) {
    final syl = app.content.exam(examId);
    final shown = <String>{};
    final out = <_Entry>[];
    if (syl != null) {
      for (final sec in syl.sections) {
        final subs = sec.allSubjectIds.map(app.content.subject).whereType<Subject>().where((s) => shown.add(s.id)).toList();
        out.add(_Entry(sectionLongName(sec.title), subs, sec.points));
      }
    }
    for (final s in app.content.subjectsForExam(examId)) {
      if (shown.add(s.id)) out.add(_Entry(s.title, [s], const []));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final entries = _entries(app);
    if (entries.isEmpty) return const EmptyState(icon: Icons.hourglass_empty_rounded, title: 'Notes coming soon');
    return LayoutBuilder(builder: (context, cons) {
      final cols = cons.maxWidth >= 700 ? 3 : 2;
      const gap = 12.0;
      final w = (cons.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final e in entries) SizedBox(width: w, height: w * 0.68, child: _SubjectCard(entry: e)),
        ],
      );
    });
  }
}

/// A subject as a picture card: short name, art, title, progress, arrow.
class _SubjectCard extends StatelessWidget {
  final _Entry entry;
  const _SubjectCard({required this.entry});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final e = entry;
    final (glow, motif) = subjectLook(e.title);
    final hasNotes = e.subjects.isNotEmpty;
    var read = 0, total = 0;
    for (final s in e.subjects) {
      final (r, n) = app.subjectProgress(s);
      read += r;
      total += n;
    }
    final done = hasNotes && read == total && total > 0;
    final card = GlowCard(
      glow: glow,
      radius: Radii.card,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      lightAt: const Alignment(-0.9, 1.0),
      semanticLabel: '${e.title}, ${hasNotes ? '$read of $total topics read' : 'notes coming soon'}',
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _SubjectScreen(entry: e))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(e.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14.5, height: 1.2, fontWeight: FontWeight.w600, letterSpacing: -0.2)),
          ),
          const SizedBox(height: 4),
          Row(children: [
            if (done) ...[const Icon(Icons.check_circle_rounded, size: 14), const SizedBox(width: 4)],
            Text(hasNotes ? '$read/$total read' : 'Syllabus only',
                style: const TextStyle(fontSize: 12, color: Color(0xCCFFFFFF), fontFeatures: [FontFeature.tabularFigures()])),
          ]),
        ],
      ),
    );
    return Stack(children: [
      Positioned.fill(child: card),
      Positioned(
        right: 0,
        top: 0,
        width: 78,
        height: 56,
        child: IgnorePointer(child: SubjectArt(motif, centre: const Offset(0.55, 0.55))),
      ),
    ]);
  }
}

/// One subject's page: a picture banner, then its topics and official points.
class _SubjectScreen extends StatelessWidget {
  final _Entry entry;
  const _SubjectScreen({required this.entry});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final e = entry;
    final (glow, motif) = subjectLook(e.title);
    var read = 0, total = 0;
    for (final s in e.subjects) {
      final (r, n) = app.subjectProgress(s);
      read += r;
      total += n;
    }
    return Scaffold(
      appBar: AppBar(title: Text(sectionShortName(e.title))),
      body: ListView(
        padding: pagePadding(context).copyWith(top: Space.s, bottom: pageEndSpace(context)),
        children: [
          CenteredColumn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 190,
                  child: Stack(children: [
                    Positioned.fill(
                      child: GlowCard(
                        glow: glow,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Spacer(),
                            Text(e.title, style: const TextStyle(fontSize: 22, height: 1.2, fontWeight: FontWeight.w600, letterSpacing: -0.4)),
                            const SizedBox(height: 4),
                            Text(total == 0 ? 'Notes coming soon' : '$read of ${plural(total, 'topic')} read',
                                style: const TextStyle(fontSize: 13.5, color: Color(0xD9FFFFFF))),
                            const SizedBox(height: 10),
                            TickBar(value: total == 0 ? 0 : read / total, height: 18),
                          ],
                        ),
                      ),
                    ),
                    Positioned(right: 0, top: 0, width: 200, height: 120, child: IgnorePointer(child: SubjectArt(motif))),
                  ]),
                ),
                for (final sub in e.subjects) ...[
                  SectionLabel(e.subjects.length > 1 || sub.title != e.title ? sub.title : 'Topics'),
                  GroupCard(children: [
                    for (var i = 0; i < sub.topics.length; i++) _TopicRow(index: i + 1, topic: sub.topics[i]),
                  ]),
                ],
                if (e.points.isNotEmpty) ...[
                  SectionLabel('Official syllabus'),
                  GroupCard(children: [
                    Padding(
                      padding: const EdgeInsets.all(Space.l),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final p in e.points)
                            Padding(
                              padding: const EdgeInsets.only(bottom: Space.s),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8, right: Space.m),
                                    child: Container(width: 5, height: 5, decoration: BoxDecoration(color: glow.base, shape: BoxShape.circle)),
                                  ),
                                  Expanded(child: Text(p, style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5))),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A topic inside an open section: status mark, title, minutes and PYQs.
class _TopicRow extends StatelessWidget {
  final int index;
  final Topic topic;
  const _TopicRow({required this.index, required this.topic});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    final read = app.isRead(topic.id);
    final started = !read && app.secondsRead(topic.id) > 0;
    final pyqDone = app.pyqsAttemptedCount(topic);
    final pyqTotal = topic.pyqs.length;
    final meta = [
      '${readMinutes(topic)} min',
      if (pyqTotal > 0) 'PYQ $pyqDone/$pyqTotal',
      if (started) 'reading',
    ].join(' · ');

    final Widget mark;
    if (read) {
      mark = Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(color: c.warm, borderRadius: BorderRadius.circular(8)),
        child: Icon(Icons.check_rounded, size: 15, color: Theme.of(context).colorScheme.surface),
      );
    } else {
      mark = Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: started ? c.warm : c.hairline, width: 1.5),
        ),
        child: Text('$index', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: started ? c.warmText : c.muted)),
      );
    }

    return InkWell(
      onTap: () => Navigator.of(context).push(ReaderScreen.route(topic.id)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 11, Space.l, 11),
        child: Row(
          children: [
            SizedBox(width: 30, child: Align(alignment: Alignment.centerLeft, child: mark)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(topic.title, style: TextStyle(fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w500, color: theme.colorScheme.onSurface)),
                  const SizedBox(height: 2),
                  Text(meta,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: pyqTotal > 0 && pyqDone == pyqTotal ? c.sage : c.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      )),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: c.muted),
          ],
        ),
      ),
    );
  }
}

/// "LDC", "LGS", "Degree".
String examShortName(String id) => Exams.shortName(id);

/// Drops a "Section 3:" or "Part I ·" prefix from a syllabus section title.
String sectionLongName(String title) => title
    .replaceFirst(RegExp(r'^\s*Section\s+\d+\s*:\s*', caseSensitive: false), '')
    .replaceFirst(RegExp(r'^\s*Part\s+[IVXLC\d]+\s*[·:.\-–—]\s*', caseSensitive: false), '')
    .trim();

/// Short subject name for app bars and labels: no prefix, no "(5 marks)",
/// no Malayalam in brackets, then a fixed short form where one fits.
String sectionShortName(String title) {
  final t = sectionLongName(title)
      .replaceAll(RegExp(r'\s*\(\s*\d+\s*marks?\s*\)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\([^)]*[\u0D00-\u0D7F][^)]*\)'), '')
      .trim();
  const short = {
    'Indian Constitution': 'Constitution',
    'Kerala Administration and Governance': 'Kerala Admin',
    'Biology and Public Health': 'Biology & Health',
    'Arts, Sports, Literature and Culture': 'Arts & Culture',
    'Computer Basics': 'Computer',
    'Important Laws': 'Laws',
    'Elementary Mathematics': 'Maths',
    'Simple Arithmetic': 'Maths',
    'General English': 'English',
    'General Knowledge': 'GK',
    'History: Freedom Struggle and Kerala Renaissance': 'History',
    'Indian Constitution: Rights and Duties': 'Constitution',
    'Geography of India': 'Geography',
    'Science, Arts, Culture and Sports': 'Arts & Culture',
    'Arts, Sports and Literature': 'Arts & Sports',
    'India after Independence': 'India since 1947',
    'General Science for LGS': 'General Science',
    'Physics and Chemistry': 'Physics & Chemistry',
    'Science and Technology': 'Sci & Tech',
    'Computer Science': 'Computer',
  };
  return short[t] ?? t;
}

/// Words in a topic's notes turned into minutes at an easy reading pace.
int readMinutes(Topic t) {
  var words = t.summary.split(RegExp(r'\s+')).length;
  for (final s in t.sections) {
    words += s.body.split(RegExp(r'\s+')).length + s.heading.split(' ').length;
  }
  return (words / 180).ceil().clamp(1, 999);
}

/// The next topic: the last one opened if it isn't finished, otherwise the
/// first unread topic of the exam in syllabus order.
Topic? nextTopic(AppState app, String examId) {
  final last = app.lastTopicId == null ? null : app.content.topic(app.lastTopicId!);
  if (last != null && !app.isRead(last.id)) return last;
  for (final s in app.content.subjectsForExam(examId)) {
    for (final t in s.topics) {
      if (!app.isRead(t.id)) return t;
    }
  }
  return last;
}
