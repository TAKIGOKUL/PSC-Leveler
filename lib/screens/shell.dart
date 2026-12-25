import 'package:flutter/services.dart' show SystemNavigator;

import '../state/app_state.dart';
import '../theme.dart';
import '../ui.dart';
import '../widgets/common.dart';
import '../widgets/glass_nav.dart';
import '../widgets/voice_setup.dart';
import 'practice_screen.dart';
import 'settings_screen.dart';
import 'study_screen.dart';

const _items = [
  PillNavItem('Study', Icons.auto_stories_outlined, Icons.auto_stories_rounded),
  PillNavItem('Practice', Icons.edit_note_outlined, Icons.edit_note_rounded),
  PillNavItem('Settings', Icons.tune_outlined, Icons.tune_rounded),
];

/// Top-level navigation: Study · Practice · Settings. A floating frosted pill
/// on phones, a slim frosted rail on wide screens.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  /// 0 Study, 1 Practice, 2 Settings.
  static void goTo(BuildContext context, int index) =>
      context.findAncestorStateOfType<_HomeShellState>()?._select(index);

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  final _visited = <int>{0};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowVoiceSetup(context);
    });
  }

  void _select(int i) => setState(() {
        _index = i;
        _visited.add(i);
      });

  Widget _page(int i) {
    if (!_visited.contains(i)) return const SizedBox.shrink();
    return switch (i) {
      0 => const StudyScreen(),
      1 => const PracticeTab(),
      _ => const SettingsScreen(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final body = IndexedStack(index: _index, children: [for (var i = 0; i < _items.length; i++) _page(i)]);
    final Widget layout;
    if (isWide(context)) {
      layout = GlassRailLayout(
        backgroundColor: Colors.transparent,
        body: body,
        rail: PillNavRail(
          items: _items,
          selectedIndex: _index,
          onSelected: _select,
        ),
      );
    } else {
      // Pages scroll under a glass pill that slides away while scrolling down.
      layout = GlassBottomNavScaffold(
        backgroundColor: Colors.transparent,
        selectedIndex: _index,
        body: body,
        navigationBar: PillNavBar(items: _items, selectedIndex: _index, onSelected: _select),
      );
    }
    // Back on the home screen asks before closing the app.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: DecoratedBox(decoration: BoxDecoration(gradient: pageGradient(context)), child: layout),
    );
  }

  bool _asking = false;

  Future<void> _confirmExit() async {
    if (_asking) return;
    _asking = true;
    final exit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Exit PSC Blaster?'),
        content: const Text('Your progress is saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Exit')),
        ],
      ),
    );
    _asking = false;
    if (exit == true) {
      if (mounted) await AppScope.read(context).saveNow();
      await SystemNavigator.pop();
    }
  }
}

/// Practice tab: the practice hub (review card and four start cards).
class PracticeTab extends StatelessWidget {
  const PracticeTab({super.key});

  @override
  Widget build(BuildContext context) => const PracticeHub();
}
