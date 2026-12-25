import 'dart:async';

import '../services/natural_voice/natural_voice.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../ui.dart';

/// First launch: asks the learner to download the natural voice, so notes are
/// read with it from the start. Shown once, only where it runs (Android)
/// and only while it isn't on the device yet.
Future<void> maybeShowVoiceSetup(BuildContext context) async {
  final app = AppScope.read(context);
  if (app.settings.voiceSetupDone) return;
  final k = app.tts.natural;
  if (k.state != NaturalVoiceState.downloading) await k.init();
  if (!context.mounted) return;
  if (!k.supported || k.ready || k.state == NaturalVoiceState.downloading) {
    app.updateSettings((s) => s.voiceSetupDone = true);
    return;
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _VoiceSetupDialog(natural: k),
  );
  app.updateSettings((s) => s.voiceSetupDone = true);
}

class _VoiceSetupDialog extends StatelessWidget {
  final NaturalVoice natural;
  const _VoiceSetupDialog({required this.natural});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ListenableBuilder(
      listenable: natural,
      builder: (context, _) {
        final k = natural;
        final started = k.state == NaturalVoiceState.downloading || k.ready;
        return AlertDialog(
          icon: Icon(k.ready ? Icons.check_circle_rounded : Icons.record_voice_over_rounded, size: 32),
          title: Text(k.ready ? 'Voice ready' : 'Download the reading voice'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                k.ready
                    ? 'Your notes will be read with the natural voice. You can change it any time in Settings.'
                    : 'PSC Blaster reads your notes aloud. The natural voice works offline after one '
                        'download of about ${NaturalVoice.downloadMb} MB. Wi-Fi is best.',
              ),
              if (k.state == NaturalVoiceState.downloading) ...[
                const SizedBox(height: 18),
                Text(k.progress >= 0.99 ? 'Unpacking…' : 'Downloading · ${(k.progress * 100).round()}%',
                    style: TextStyle(color: c.muted)),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: k.progress >= 0.99 ? null : k.progress, minHeight: 4),
                const SizedBox(height: 10),
                Text('You can keep studying. The download carries on in the background.',
                    style: TextStyle(color: c.muted, fontSize: 13)),
              ],
              if (k.state == NaturalVoiceState.failed && k.error != null) ...[
                const SizedBox(height: 14),
                Text(k.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
          actions: [
            if (!started)
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Later')),
            if (!started)
              FilledButton.icon(
                onPressed: () => unawaited(k.download()),
                icon: const Icon(Icons.download_rounded),
                label: Text(k.state == NaturalVoiceState.failed ? 'Try again' : 'Download'),
              ),
            if (started)
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(k.ready ? 'Done' : 'Keep studying'),
              ),
          ],
        );
      },
    );
  }
}
