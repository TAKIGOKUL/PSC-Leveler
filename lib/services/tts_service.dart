import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'web_bridge.dart' show webSpeechSupported;

import '../state/app_state.dart';
import '../utils/sentences.dart';
import '../utils/speech_lang.dart';
import '../utils/text_utils.dart' show chunkForSpeech;
import 'net_probe.dart';
import 'kokoro/kokoro_engine.dart';

class TtsVoice {
  final String name;
  final String locale;
  final String? quality; // Android: "very high", "high", ...
  final bool network;
  final bool notInstalled;
  final int score;
  const TtsVoice(this.name, this.locale, {this.quality, this.network = false, this.notInstalled = false, this.score = 0});

  Map<String, String> get asMap => {'name': name, 'locale': locale};

  /// Readable label for the voice picker.
  String get label {
    var n = name;
    // Android names look like "en-in-x-ena-local"; make them friendlier.
    if (RegExp(r'^[a-z]{2}-[a-z]{2}-x-').hasMatch(n)) {
      final parts = n.split('-');
      n = 'Voice ${parts.length > 3 ? parts[3].toUpperCase() : n}${network ? ' (online)' : ''}';
    }
    return '$n · $locale';
  }
}

enum SpeakState { idle, playing, paused }

/// One unit of speech: a sentence (split into engine-sized chunks).
class SpeechItem {
  final List<String> chunks;
  final int section;
  final int chars;

  /// Language to speak it in; null until [prepareSpeech] has looked at it.
  final SpeechLang? lang;
  const SpeechItem(this.chunks, {this.section = 0, required this.chars, this.lang});

  bool get silent => lang == SpeechLang.none || chunks.isEmpty;
}

/// Decides the language of a sentence and filters its text (see
/// speech_lang.dart): English sentences lose their Malayalam, Malayalam
/// sentences lose bracketed English glosses, and a sentence with nothing left
/// to say becomes silent. The item keeps its place, so the highlight stays
/// in step with the sentence list.
SpeechItem prepareSpeech(SpeechItem item) {
  if (item.lang != null) return item;
  final plan = planSpeech(item.chunks.join(' '));
  if (plan.isSilent) return SpeechItem(const [], section: item.section, chars: 0, lang: SpeechLang.none);
  final chunks = plan.text == item.chunks.join(' ') ? item.chunks : chunkForSpeech(plan.text, max: 240);
  return SpeechItem(chunks, section: item.section, chars: plan.text.length, lang: plan.lang);
}

/// Reads a list of sentences aloud, one at a time, and reports which one is
/// playing. Pause is stop + remembered sentence, which behaves the same on
/// Android and the web. Start times of spoken sentences are kept on a
/// playback clock so [rewind] can step back about ten seconds.
class TtsService extends ChangeNotifier {
  final FlutterTts _tts = FlutterTts();

  /// On-device Kokoro voice (Android). The browser voice is used on the web.
  final KokoroEngine kokoro = KokoroEngine();
  AppState? _app;

  List<TtsVoice> voices = [];

  /// True when [voices] holds only Indian English voices; false when the
  /// device has none and other English voices are offered instead.
  bool indianVoices = false;

  static bool isIndianEnglish(String locale) => locale.toLowerCase().replaceAll('_', '-').startsWith('en-in');
  TtsVoice? voice;
  bool voicesLoaded = false;

  /// System voices for Malayalam (ml-IN), best first. Malayalam sentences are
  /// read with the first one; with none they are skipped silently.
  List<TtsVoice> malayalamVoices = [];
  bool _malayalamLanguage = false; // engine accepts ml-IN without a listed voice

  /// Language currently set on the system engine.
  SpeechLang? _engineLang;

  /// Why nothing can be heard, when the browser offers no voice or speech
  /// never starts. Null when reading aloud works or has not been tried.
  String? noVoice;
  int _fails = 0;

  static const _noVoiceText = 'This browser has no voice for reading aloud. Open the page in Chrome to hear it.';

  SpeakState state = SpeakState.idle;
  String? ownerId; // id of the page that started playback

  /// Index of the sentence being read (or paused on); -1 when idle.
  int sentence = -1;

  List<SpeechItem> _items = [];
  int _chunk = 0;
  int _gen = 0;
  Completer<void>? _done;
  bool _started = false;
  bool _disposed = false;

  /// Voice used for this session instead of [voice] (offline fallback).
  TtsVoice? _override;

  final Stopwatch _clock = Stopwatch();
  late final SpeechTimeline timeline = SpeechTimeline(
    estimate: (i) => i >= 0 && i < _items.length ? estimateSpeech(_items[i].chars, speed) : const Duration(seconds: 3),
  );

  void attach(AppState app) {
    _app = app;
    _init();
  }

  double get speed => _app?.settings.speed ?? 1.1;

  int get sentenceCount => _items.length;

  /// Section of the sentence being read, or -1.
  int get section => sentence >= 0 && sentence < _items.length ? _items[sentence].section : -1;

  bool get isActive => state != SpeakState.idle;

  Future<void> _init() async {
    kokoro.addListener(_kokoroChanged);
    unawaited(kokoro.init());
    if (kIsWeb && !webSpeechSupported) {
      noVoice = _noVoiceText;
      voicesLoaded = true;
      notifyListeners();
      return;
    }
    try {
      _tts.setStartHandler(() {
        _started = true;
        if (noVoice != null) {
          noVoice = null;
          if (!_disposed) notifyListeners();
        }
      });
      _tts.setCompletionHandler(_complete);
      _tts.setErrorHandler((_) => _complete());
      _tts.setCancelHandler(_complete);
      await _tts.awaitSpeakCompletion(false);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
    } catch (_) {}
    await _loadVoices();
  }

  KokoroState? _lastKokoroState;

  void _kokoroChanged() {
    final s = kokoro.state;
    // Just downloaded: load the model now so the first read starts quickly.
    if (s == KokoroState.ready && _lastKokoroState == KokoroState.downloading) warmUp();
    _lastKokoroState = s;
    if (!_disposed) notifyListeners();
  }

  /// Loads Kokoro ahead of time (called when a topic opens), so pressing play
  /// doesn't wait for the model to load.
  void warmUp() {
    if (usingKokoro) unawaited(kokoro.warmUp());
  }

  /// Chunk index from which playback (re)started; the first Kokoro chunk
  /// after a start is cut short so audio begins sooner.
  bool _fresh = false;

  /// Splits [text] into a short opening part and the rest, at a comma or
  /// a word break, so Kokoro has less to generate before it can speak.
  static List<String> splitForQuickStart(String text, {int max = 70}) {
    final t = text.trim();
    if (t.length <= max + 20) return [t];
    final clause = RegExp(r'[,;:]\s');
    for (final m in clause.allMatches(t)) {
      if (m.start >= 20 && m.start <= max) {
        return [t.substring(0, m.start + 1).trim(), t.substring(m.end).trim()];
      }
    }
    var cut = t.lastIndexOf(' ', max);
    if (cut < 20) return [t];
    return [t.substring(0, cut).trim(), t.substring(cut + 1).trim()];
  }

  static const kokoroPrefix = 'kokoro:';

  /// True when sentences are spoken by Kokoro: it is downloaded and either
  /// chosen, or the voice is on Automatic.
  bool get usingKokoro {
    if (!kokoro.ready) return false;
    final n = _app?.settings.voiceName;
    return n == null || n.startsWith(kokoroPrefix);
  }

  bool get kokoroChosen => (_app?.settings.voiceName ?? '').startsWith(kokoroPrefix);

  KokoroVoice get kokoroVoice {
    final n = _app?.settings.voiceName;
    return kokoroVoiceById(n != null && n.startsWith(kokoroPrefix) ? n.substring(kokoroPrefix.length) : null);
  }

  /// Short name of the voice that will read, for settings and the reader.
  String get voiceLabel {
    if (usingKokoro) return 'Kokoro · ${kokoroVoice.name} (${kokoroVoice.accent})';
    if (_app?.settings.voiceName == null || kokoroChosen) {
      return bestVoice?.label ?? (voicesLoaded ? 'system default' : 'loading…');
    }
    return voice?.label ?? _app!.settings.voiceName!;
  }

  Future<void> setKokoroVoice(KokoroVoice v) async {
    final app = _app;
    if (app == null) return;
    app.updateSettings((s) {
      s.voiceName = '$kokoroPrefix${v.id}';
      s.voiceLocale = null;
    });
    notifyListeners();
    if (state == SpeakState.playing) {
      _restartCurrent();
    } else {
      await preview();
    }
  }

  void _complete() {
    final d = _done;
    if (d != null && !d.isCompleted) d.complete();
  }

  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _loadVoices() async {
    // Browsers fill the voice list asynchronously; Android needs the engine
    // to finish binding. Retry for a few seconds.
    final offline = _android ? !(await isOnline()) : false;
    for (var i = 0; i < 16 && !_disposed; i++) {
      try {
        final raw = await _tts.getVoices;
        if (raw is List && raw.isNotEmpty) {
          final list = <TtsVoice>[];
          final ml = <TtsVoice>[];
          for (final v in raw) {
            if (v is! Map) continue;
            final name = (v['name'] ?? '').toString();
            final locale = (v['locale'] ?? '').toString();
            if (name.isEmpty) continue;
            final loc = locale.toLowerCase().replaceAll('_', '-');
            final malayalam = loc.startsWith('ml');
            if (!loc.startsWith('en') && !malayalam) continue;
            final quality = v['quality']?.toString();
            final network = v['network_required']?.toString() == '1' ||
                v['network_required'] == true ||
                name.toLowerCase().contains('network');
            final notInstalled = (v['features'] ?? '').toString().toLowerCase().contains('notinstalled');
            (malayalam ? ml : list).add(TtsVoice(name, locale,
                quality: quality,
                network: network,
                notInstalled: notInstalled,
                score: scoreVoice(name, locale,
                    quality: quality, network: network, notInstalled: notInstalled, android: _android, offline: offline)));
          }
          int byScore(TtsVoice a, TtsVoice b) => b.score != a.score ? b.score.compareTo(a.score) : a.name.compareTo(b.name);
          ml
            ..removeWhere((v) => v.notInstalled)
            ..sort(byScore);
          malayalamVoices = ml;
          if (list.isNotEmpty) {
            list.sort(byScore);
            // Only Indian English (en-IN) device voices are offered: they say
            // Kerala names properly. Other English voices are kept only when
            // the device has no en-IN voice, so reading never goes silent.
            final indian = list.where((v) => isIndianEnglish(v.locale)).toList();
            voices = indian.isNotEmpty ? indian : list;
            indianVoices = indian.isNotEmpty;
            break;
          }
        }
      } catch (_) {}
      await Future<void>.delayed(Duration(milliseconds: i < 4 ? 300 : 700));
    }
    if (malayalamVoices.isEmpty && !kIsWeb) {
      // Android and iOS may speak Malayalam without listing a voice for it.
      try {
        final r = await _tts.isLanguageAvailable(malayalamLocale);
        _malayalamLanguage = r == true || r == 1;
      } catch (_) {}
    }
    voicesLoaded = true;
    if (kIsWeb && voices.isEmpty) noVoice = _noVoiceText;
    await _applyVoice();
    if (!_disposed) notifyListeners();
  }

  /// Higher is softer / more natural. On Android, high and very high quality
  /// voices that work on the device are preferred; network-only voices lose
  /// a little always and a lot when the device is offline.
  static int scoreVoice(
    String name,
    String locale, {
    String? quality,
    bool network = false,
    bool notInstalled = false,
    bool android = false,
    bool offline = false,
  }) {
    final n = name.toLowerCase();
    final l = locale.toLowerCase().replaceAll('_', '-');
    var s = 0;
    const natural = ['natural', 'neural', 'enhanced', 'premium', 'wavenet', 'studio', 'journey', 'siri'];
    if (natural.any(n.contains)) s += 100;
    const calm = [
      'aria', 'jenny', 'sonia', 'neerja', 'samantha', 'google uk english female', 'libby', 'natasha',
      'ava', 'emma', 'michelle', 'serena', 'karen', 'moira', 'tessa', 'zira', 'hazel', 'susan', 'heera',
      'veena', 'kate', 'fiona', 'victoria', 'allison', 'female', 'clara', 'nancy', 'joanna', 'salli',
    ];
    if (calm.any(n.contains)) s += 50;
    const harsh = ['male', 'david', 'mark', 'guy', 'ryan', 'daniel', 'george', 'james', 'fred', 'ravi', 'prabhat', 'alex', 'thomas', 'rishi'];
    if (harsh.any((h) => RegExp('\\b$h\\b').hasMatch(n)) && !n.contains('female')) s -= 40;
    const robotic = ['espeak', 'compact', 'whisper', 'bad news', 'bells', 'zarvox', 'trinoids', 'albert', 'cellos', 'organ', 'jester', 'bubbles', 'boing'];
    if (robotic.any(n.contains)) s -= 200;
    final q = (quality ?? '').toLowerCase().trim();
    if (q == 'very high') {
      s += 40;
    } else if (q == 'high') {
      s += 30;
    } else if (q == 'very low') {
      s -= 40;
    } else if (q == 'low') {
      s -= 20;
    }
    if (notInstalled) s -= 150;
    if (android && network) s -= offline ? 300 : 15;
    if (l.startsWith('en-in')) {
      s += 12;
    } else if (l.startsWith('en-gb')) {
      s += 10;
    } else if (l.startsWith('en-us')) {
      s += 8;
    }
    if (n.startsWith('google')) s += 6; // Chrome's Google voices are smoother than the OS default
    return s;
  }

  TtsVoice? get bestVoice => voices.isEmpty ? null : voices.first;

  TtsVoice? get _bestLocalVoice {
    for (final v in voices) {
      if (!v.network && !v.notInstalled) return v;
    }
    return null;
  }

  Future<void> _applyVoice() async {
    final app = _app;
    TtsVoice? chosen;
    if (app?.settings.voiceName != null) {
      for (final v in voices) {
        if (v.name == app!.settings.voiceName && (app.settings.voiceLocale == null || v.locale == app.settings.voiceLocale)) {
          chosen = v;
          break;
        }
      }
    }
    chosen ??= bestVoice;
    voice = chosen;
    final use = _override ?? chosen;
    try {
      if (use != null) {
        await _tts.setVoice(use.asMap);
      } else if (_engineLang == SpeechLang.malayalam) {
        await _tts.setLanguage('en-US');
      }
      await _applyRate();
    } catch (_) {}
    _engineLang = SpeechLang.english;
  }

  /// True when a Malayalam system voice can read Malayalam sentences.
  bool get canSpeakMalayalam => malayalamVoices.isNotEmpty || _malayalamLanguage;

  /// Switches the system engine to [lang] if it isn't already. Returns false
  /// when that language can't be spoken.
  Future<bool> _useLanguage(SpeechLang lang) async {
    if (lang == SpeechLang.none) return false;
    if (_engineLang == lang) return true;
    try {
      if (lang == SpeechLang.malayalam) {
        if (!canSpeakMalayalam) return false;
        final v = malayalamVoices.isEmpty ? null : malayalamVoices.first;
        if (v != null) {
          await _tts.setVoice(v.asMap);
        } else {
          await _tts.setLanguage(malayalamLocale);
        }
        _engineLang = SpeechLang.malayalam;
        await _applyRate();
        return true;
      }
      await _applyVoice(); // back to the English voice
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _applyRate() async {
    // flutter_tts maps Android's 1.0 to 0.5; the browser uses 1.0 as normal.
    final r = kIsWeb ? speed : speed * 0.5;
    try {
      await _tts.setSpeechRate(r);
    } catch (_) {}
  }

  Future<void> setVoice(TtsVoice? v) async {
    final app = _app;
    if (app == null) return;
    app.updateSettings((s) {
      s.voiceName = v?.name;
      s.voiceLocale = v?.locale;
    });
    _override = null;
    await _applyVoice();
    notifyListeners();
    if (state == SpeakState.playing) _restartCurrent();
  }

  Future<void> setSpeed(double v) async {
    final app = _app;
    if (app == null) return;
    app.updateSettings((s) => s.speed = (v * 20).roundToDouble() / 20);
    await _applyRate();
    notifyListeners();
    if (state == SpeakState.playing) _restartCurrent();
  }

  /// True while a Kokoro sample is being made (a few seconds the first time).
  bool get preparingPreview => _preparing;
  bool _preparing = false;
  int _previews = 0;

  void _setPreparing(bool v) {
    if (_preparing == v) return;
    _preparing = v;
    notifyListeners();
  }

  Future<void> preview() async {
    final mine = ++_previews;
    if (usingKokoro) _setPreparing(true);
    await stop();
    if (mine != _previews) return; // a newer tap took over
    const sample = 'Hello, this is how your notes will sound.';
    if (usingKokoro) {
      final gen = ++_gen;
      _setPreparing(true);
      final spoken = await kokoro.speak(sample, sid: kokoroVoice.sid, speed: speed, sample: true, onStart: () {
        if (gen == _gen) _setPreparing(false);
      });
      if (gen != _gen) return;
      _setPreparing(false);
      if (spoken) return;
    } else {
      _setPreparing(false);
    }
    await _applyVoice();
    try {
      await _tts.speak(sample);
    } catch (_) {}
  }

  /// When the chosen voice needs the network and the device is offline,
  /// use the best on-device voice for now (the saved choice is kept).
  Future<void> _checkOffline() async {
    if (!_android) return;
    final v = voice;
    if (v == null || !v.network) {
      _override = null;
      return;
    }
    final online = await isOnline();
    final local = _bestLocalVoice;
    _override = online || local == null ? null : local;
  }

  // ------------------------------------------------------------ playback
  bool isPlayingFor(String id) => ownerId == id && state != SpeakState.idle;

  /// Start reading [items] from sentence [from].
  Future<void> play(String owner, List<SpeechItem> items, {int from = 0}) async {
    await _halt();
    ownerId = owner;
    _items = [for (final i in items) prepareSpeech(i)];
    timeline.clear();
    _clock
      ..stop()
      ..reset();
    sentence = from.clamp(0, items.isEmpty ? 0 : items.length - 1);
    _chunk = 0;
    await _checkOffline();
    await _applyVoice();
    _run();
  }

  Future<void> pause() async {
    if (state != SpeakState.playing) return;
    await _halt();
    state = SpeakState.paused;
    notifyListeners();
  }

  Future<void> resume() async {
    if (state != SpeakState.paused) return;
    _chunk = 0; // restart the sentence that was cut off
    _run();
  }

  Future<void> stop() async {
    await _halt();
    state = SpeakState.idle;
    sentence = -1;
    _chunk = 0;
    ownerId = null;
    timeline.clear();
    if (!_disposed) notifyListeners();
  }

  /// Jump to sentence [i] while playing or paused (starts playing).
  Future<void> jumpTo(int i) async {
    if (_items.isEmpty) return;
    await _halt();
    sentence = i.clamp(0, _items.length - 1);
    _chunk = 0;
    _run();
  }

  /// Forward to the next sentence.
  Future<void> next() async {
    if (_items.isEmpty || sentence < 0) return;
    if (sentence + 1 >= _items.length) return;
    await jumpTo(sentence + 1);
  }

  /// Back to the previous sentence.
  Future<void> previous() async {
    if (_items.isEmpty || sentence < 0) return;
    await jumpTo(sentence > 0 ? sentence - 1 : 0);
  }

  /// Step back to the sentence that was playing about [back] ago.
  Future<void> rewind({Duration back = const Duration(seconds: 10)}) async {
    if (_items.isEmpty || sentence < 0) return;
    final target = timeline.rewindTarget(sentence, _clock.elapsed, back: back);
    await jumpTo(target);
  }

  Future<void> _restartCurrent() async {
    await _halt();
    _chunk = 0;
    _run();
  }

  Future<void> _halt() async {
    _gen++;
    _preparing = false;
    _clock.stop();
    _complete();
    try {
      await kokoro.stop();
    } catch (_) {}
    try {
      await _tts.stop();
    } catch (_) {}
    // The web engine updates its state asynchronously after cancel.
    await Future<void>.delayed(Duration(milliseconds: kIsWeb ? 200 : 60));
  }

  Future<void> _run() async {
    final gen = ++_gen;
    _fresh = true;
    state = SpeakState.playing;
    _clock.start();
    notifyListeners();
    while (gen == _gen && sentence >= 0 && sentence < _items.length) {
      var item = _items[sentence];
      if (_chunk == 0) timeline.start(sentence, _clock.elapsed);
      final malayalam = item.lang == SpeechLang.malayalam;
      // Nothing to say (only Malayalam with no Malayalam voice, or only
      // brackets): the highlight passes over it without a sound.
      var skip = item.silent || (malayalam && !canSpeakMalayalam);
      if (!skip && (malayalam || !usingKokoro)) {
        skip = !await _useLanguage(malayalam ? SpeechLang.malayalam : SpeechLang.english);
        if (gen != _gen) return;
      }
      if (skip) _chunk = item.chunks.length;
      while (gen == _gen && _chunk < item.chunks.length) {
        var text = item.chunks[_chunk];
        // Kokoro reads English only; Malayalam goes to the system voice.
        if (usingKokoro && !malayalam) {
          if (_fresh) {
            _fresh = false;
            final parts = splitForQuickStart(text);
            if (parts.length == 2) {
              final chunks = [...item.chunks]..replaceRange(_chunk, _chunk + 1, parts);
              item = _items[sentence] = SpeechItem(chunks, section: item.section, chars: item.chars, lang: item.lang);
              text = parts.first;
            }
          }
          String? upcoming;
          if (_chunk + 1 < item.chunks.length) {
            upcoming = item.chunks[_chunk + 1];
          } else if (sentence + 1 < _items.length) {
            final nextItem = _items[sentence + 1];
            if (nextItem.lang != SpeechLang.malayalam && nextItem.chunks.isNotEmpty) upcoming = nextItem.chunks.first;
          }
          final spoken = await kokoro.speak(text, sid: kokoroVoice.sid, speed: speed, upcoming: upcoming);
          if (gen != _gen) return;
          if (spoken) {
            _chunk++;
            continue;
          }
          // Kokoro failed on this sentence: read it with the system voice.
          await _useLanguage(SpeechLang.english);
          if (gen != _gen) return;
        }
        var ok = await _speakChunk(text, gen);
        if (gen != _gen) return;
        if (!ok && malayalam) {
          // The Malayalam voice didn't start: skip the rest of this sentence
          // quietly rather than stopping read-aloud for the English notes.
          _chunk = item.chunks.length;
          break;
        }
        if (!ok) {
          // A network voice may fail when offline: switch to an on-device one.
          final cur = _override ?? voice;
          final local = _bestLocalVoice;
          if (cur != null && cur.network && local != null && local != cur) {
            _override = local;
            try {
              await _tts.setVoice(local.asMap);
            } catch (_) {}
          } else {
            await Future<void>.delayed(const Duration(milliseconds: 300));
          }
          if (gen != _gen) return;
          ok = await _speakChunk(text, gen);
          if (gen != _gen) return;
        }
        if (ok) {
          _fails = 0;
        } else if (++_fails >= 2 && !usingKokoro) {
          // Speech never started twice in a row: stop instead of moving the
          // highlight along in silence, and say why.
          _fails = 0;
          noVoice = _noVoiceText;
          _gen++;
          _clock.stop();
          state = SpeakState.paused;
          notifyListeners();
          return;
        }
        _chunk++;
      }
      if (gen != _gen) return;
      timeline.finish(sentence, _clock.elapsed);
      if (sentence + 1 < _items.length) {
        final newSection = _items[sentence + 1].section != item.section;
        sentence++;
        _chunk = 0;
        notifyListeners();
        if (newSection) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      } else {
        break;
      }
    }
    if (gen == _gen) {
      _clock.stop();
      state = SpeakState.idle;
      sentence = -1;
      _chunk = 0;
      ownerId = null;
      notifyListeners();
    }
  }

  /// Speaks one chunk and waits for it to finish. Returns false when the
  /// engine never started speaking.
  Future<bool> _speakChunk(String text, int gen) async {
    _started = false;
    final done = Completer<void>();
    _done = done;
    try {
      await _tts.speak(text);
    } catch (_) {
      return false;
    }
    // Generous timeout: about 12 characters per second at normal speed.
    final expected = Duration(milliseconds: (text.length / (12 * speed) * 1000).round() * 2 + 4000);
    var startWait = 0;
    final sw = Stopwatch()..start();
    while (!done.isCompleted && gen == _gen) {
      await Future.any([done.future, Future<void>.delayed(const Duration(milliseconds: 200))]);
      if (!_started && !done.isCompleted) {
        startWait += 200;
        if (startWait > 4000) return false;
      }
      if (sw.elapsed > expected) break;
    }
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _gen++;
    try {
      _tts.stop();
    } catch (_) {}
    kokoro.removeListener(_kokoroChanged);
    kokoro.dispose();
    super.dispose();
  }
}
