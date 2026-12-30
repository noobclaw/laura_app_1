import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';

import 'package:autosnore/tool/app_theme.dart';
import 'package:autosnore/tool/audio_math.dart';
import 'package:autosnore/tool/detector.dart';
import 'package:autosnore/tool/models.dart';
import 'package:autosnore/tool/recording_controller.dart';
import 'package:autosnore/tool/recording_screen.dart';
import 'package:autosnore/tool/store.dart';
import 'package:autosnore/tool/ui/report_screen.dart';
import 'package:autosnore/tool/ui/ridge.dart';

class _TestController extends RecordingController {
  _TestController({this.ready, this.writable = true}) : super(sensitivity: 0.5);

  final Completer<void>? ready;
  final bool writable;
  int opens = 0;

  @override
  Future<MicPermission> ensurePermission() async => MicPermission.granted;

  @override
  Future<bool> checkStorageWritable() async => writable;

  @override
  Future<Stream<Uint8List>> openStream() async {
    opens++;
    await ready?.future;
    return const Stream<Uint8List>.empty();
  }

  void reportEvents(int count) {
    eventCount = count;
    notifyListeners();
  }
}

class _CheckpointStore extends AutoSnoreStore {
  int writes = 0;

  @override
  void saveInProgress(SleepSession s) {
    writes++;
    inProgress = s;
  }
}

const _night = SleepSession(
  id: 'review',
  startMs: 0,
  endMs: 360000,
  interruptedMs: 60000,
  sensitivity: 0.8,
  endedEarly: true,
  events: [
    SnoreEvent(startMs: 0, durationMs: 1000, peakDb: -20, avgDb: -24),
    SnoreEvent(startMs: 3000, durationMs: 2000, peakDb: -30, avgDb: -32),
    SnoreEvent(startMs: 30000, durationMs: 500, peakDb: -8, avgDb: -12),
    SnoreEvent(startMs: 60000, durationMs: 1000, peakDb: -29, avgDb: -33),
  ],
);

/// Little-endian PCM16 mono buffer of [n] samples all at [amp].
Uint8List pcm(int n, int amp) {
  final bytes = Uint8List(n * 2);
  final bd = ByteData.sublistView(bytes);
  for (int i = 0; i < n; i++) {
    bd.setInt16(i * 2, amp, Endian.little);
  }
  return bytes;
}

/// Run the detector over a (timeMs, db) script, returning all events including
/// the one flushed at end of stream.
List<SnoreEvent> runDetector(
    SnoreDetector d, List<(int, double)> samples) {
  final out = <SnoreEvent>[];
  for (final (t, db) in samples) {
    final e = d.addSample(t, db);
    if (e != null) out.add(e);
  }
  final tail = d.finish();
  if (tail != null) out.add(tail);
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rmsDbfsPcm16', () {
    test('empty buffer is silence', () {
      expect(rmsDbfsPcm16(Uint8List(0)), kSilenceDb);
      expect(rmsDbfsPcm16(pcm(100, 0)), kSilenceDb);
    });

    test('full-scale is near 0 dBFS', () {
      expect(rmsDbfsPcm16(pcm(200, 32767)), greaterThan(-1.0));
      expect(rmsDbfsPcm16(pcm(200, 32767)), lessThanOrEqualTo(0.0));
    });

    test('tenth of full scale is about -20 dBFS', () {
      final db = rmsDbfsPcm16(pcm(200, 3277)); // 0.1 * 32768
      expect(db, closeTo(-20.0, 0.5));
    });

    test('louder input yields higher dBFS', () {
      final quiet = rmsDbfsPcm16(pcm(200, 300));
      final loud = rmsDbfsPcm16(pcm(200, 8000));
      expect(loud, greaterThan(quiet));
    });
  });

  group('SnoreConfig', () {
    test('sensitivity maps to effective threshold', () {
      expect(const SnoreConfig(sensitivity: 0.5).effectiveThresholdDb,
          closeTo(12.0, 1e-9));
      expect(const SnoreConfig(sensitivity: 1.0).effectiveThresholdDb,
          closeTo(6.0, 1e-9));
      expect(const SnoreConfig(sensitivity: 0.0).effectiveThresholdDb,
          closeTo(18.0, 1e-9));
    });
  });

  group('SnoreDetector', () {
    test('a sustained loud burst produces one event', () {
      final d = SnoreDetector();
      final samples = <(int, double)>[
        for (int t = 0; t <= 800; t += 200) (t, -55.0), // quiet
        for (int t = 1000; t <= 2000; t += 200) (t, -30.0), // loud ~1s
        for (int t = 2200; t <= 3000; t += 200) (t, -55.0), // quiet
      ];
      final events = runDetector(d, samples);
      // Six 200 ms windows (1000..2000 inclusive) = 1.2 s of loud audio.
      expect(events.length, 1);
      expect(events.first.durationMs, 1200);
      expect(events.first.peakDb, closeTo(-30.0, 0.1));
    });

    test('a 1 s burst (five windows) measures exactly 1000 ms', () {
      final d = SnoreDetector();
      final samples = <(int, double)>[
        for (int t = 0; t < 1000; t += 200) (t, -55.0),
        for (int t = 1000; t < 2000; t += 200) (t, -30.0),
        for (int t = 2000; t < 3000; t += 200) (t, -55.0),
      ];
      final events = runDetector(d, samples);
      expect(events.length, 1);
      expect(events.first.startMs, 1000);
      expect(events.first.durationMs, 1000);
    });

    test('a pure quiet night produces no events', () {
      final d = SnoreDetector();
      final samples = [for (int t = 0; t <= 5000; t += 200) (t, -58.0)];
      expect(runDetector(d, samples), isEmpty);
    });

    test('a too-short blip is filtered out', () {
      final d = SnoreDetector();
      final samples = <(int, double)>[
        for (int t = 0; t <= 800; t += 200) (t, -55.0),
        (1000, -25.0), // single 200ms blip < minEventMs
        for (int t = 1200; t <= 2000; t += 200) (t, -55.0),
      ];
      expect(runDetector(d, samples), isEmpty);
    });

    test('an event still open at end of stream is flushed', () {
      final d = SnoreDetector();
      final samples = <(int, double)>[
        for (int t = 0; t <= 800; t += 200) (t, -55.0),
        for (int t = 1000; t <= 2000; t += 200) (t, -28.0),
      ];
      final events = runDetector(d, samples);
      expect(events.length, 1);
      expect(events.first.startMs, 1000);
    });

    test('steady loud room does not lock into one whole-night event', () {
      // Continuous loud ambient for a minute: must be capped + recalibrated,
      // not emitted as a single 60s (or whole-night) "snore".
      final d = SnoreDetector(config: const SnoreConfig(maxEventMs: 20000));
      final samples = [for (int t = 0; t <= 60000; t += 200) (t, -30.0)];
      final events = runDetector(d, samples);
      expect(events.length, 1);
      expect(events.first.durationMs, lessThanOrEqualTo(20000));
    });
  });

  group('SleepSession aggregation', () {
    SleepSession make(List<SnoreEvent> events, {int hours = 1}) => SleepSession(
          id: 't',
          startMs: 0,
          endMs: hours * 3600000,
          events: events,
        );

    test('counts, index and percent', () {
      final s = make([
        const SnoreEvent(startMs: 0, durationMs: 1000, peakDb: -30, avgDb: -32),
        const SnoreEvent(
            startMs: 5000, durationMs: 2000, peakDb: -20, avgDb: -24),
      ]);
      expect(s.snoreCount, 2);
      expect(s.totalSnoreMs, 3000);
      expect(s.snoreIndexPerHour, closeTo(2.0, 1e-9));
      expect(s.snorePercent, closeTo(3000 / 3600000 * 100, 1e-9));
      expect(s.loudest!.peakDb, -20);
    });

    test('empty session is all zero and quiet', () {
      final s = make([]);
      expect(s.snoreCount, 0);
      expect(s.snoreIndexPerHour, 0);
      expect(s.snorePercent, 0);
      expect(s.loudest, isNull);
      expect(s.score, 0);
      expect(s.band, SnoreBand.quiet);
    });

    test('zero-duration session never divides by zero', () {
      final s = SleepSession(
          id: 'x',
          startMs: 100,
          endMs: 100,
          events: const [
            SnoreEvent(startMs: 100, durationMs: 10, peakDb: -20, avgDb: -22)
          ]);
      expect(s.snoreIndexPerHour, 0);
      expect(s.snorePercent, 0);
      expect(s.score, 0);
    });

    test('score is monotonic and banded', () {
      // ~30% of a 1h night noisy + high index → loud band.
      final many = [
        for (int i = 0; i < 100; i++)
          SnoreEvent(
              startMs: i * 10000, durationMs: 10000, peakDb: -15, avgDb: -18),
      ];
      final loud = SleepSession(
          id: 'l', startMs: 0, endMs: 3600000, events: many);
      expect(loud.snorePercent, greaterThan(25));
      expect(loud.score, greaterThan(50));
      expect(loud.band, SnoreBand.loud);
    });

    test('rhythmic events counted within breathing interval', () {
      final s = make([
        const SnoreEvent(startMs: 0, durationMs: 500, peakDb: -25, avgDb: -27),
        const SnoreEvent(
            startMs: 3000, durationMs: 500, peakDb: -25, avgDb: -27),
        const SnoreEvent(
            startMs: 6000, durationMs: 500, peakDb: -25, avgDb: -27),
        const SnoreEvent(
            startMs: 20000, durationMs: 500, peakDb: -25, avgDb: -27),
      ]);
      // First three are 3s apart (rhythmic); the last is isolated.
      expect(s.rhythmicCount, 3);
    });
  });

  group('JSON round-trip', () {
    test('legacy events default to included and exclusions survive reload', () {
      final legacy = SnoreEvent.fromJson({
        'startMs': 123,
        'durationMs': 600,
        'peakDb': -16,
        'avgDb': -20,
      });
      expect(legacy.excluded, isFalse);
      final saved = legacy.copyWith(excluded: true).toJson();
      expect(SnoreEvent.fromJson(saved).excluded, isTrue);
      expect(legacy.excluded, isFalse);
    });

    test('SnoreEvent survives toJson/fromJson', () {
      const e =
          SnoreEvent(startMs: 123, durationMs: 456, peakDb: -12.5, avgDb: -18.2);
      final back = SnoreEvent.fromJson(e.toJson());
      expect(back.startMs, e.startMs);
      expect(back.durationMs, e.durationMs);
      expect(back.peakDb, e.peakDb);
      expect(back.avgDb, e.avgDb);
    });

    test('SleepSession survives toJson/fromJson', () {
      final s = SleepSession(
        id: 'night-1',
        startMs: 1000,
        endMs: 2000,
        sensitivity: 0.7,
        events: const [
          SnoreEvent(startMs: 1100, durationMs: 300, peakDb: -22, avgDb: -25),
        ],
      );
      final back = SleepSession.fromJson(s.toJson());
      expect(back.id, s.id);
      expect(back.startMs, s.startMs);
      expect(back.endMs, s.endMs);
      expect(back.sensitivity, 0.7);
      expect(back.endedEarly, false);
      expect(back.events.length, 1);
      expect(back.events.first.peakDb, -22);
    });

    test('endedEarly flag round-trips and defaults false on legacy JSON', () {
      final s = SleepSession(
          id: 'e', startMs: 0, endMs: 10, events: const [], endedEarly: true);
      expect(SleepSession.fromJson(s.toJson()).endedEarly, true);
      // Legacy record with no endedEarly key.
      final legacy = SleepSession.fromJson(
          {'id': 'l', 'startMs': 0, 'endMs': 10, 'events': []});
      expect(legacy.endedEarly, false);
    });
  });

  group('Noise review', () {
    test('legacy Pro history survives storage probing, edits and reload', () async {
      final docs = await Directory.systemTemp.createTemp('autosnore_history_');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => docs.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await docs.delete(recursive: true);
      });
      final engine = RecordingController(sensitivity: 0.5);
      addTearDown(engine.dispose);
      expect(await engine.checkStorageWritable(), isTrue);
      expect(await docs.list().toList(), isEmpty);

      final history = File('${docs.path}/autosnore.json');
      await history.writeAsString(jsonEncode({
        'pro': true,
        'briefingSeen': true,
        'sensitivity': 0.7,
        'sessions': [_night.toJson()],
      }));
      final store = AutoSnoreStore();
      addTearDown(store.dispose);
      await store.load();
      expect(store.sessions.single.snoreCount, 4);
      expect(store.excludeLowConfidenceEvents(_night.id), 2);
      await store.flushForTest();

      final reloaded = AutoSnoreStore();
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.pro, isTrue);
      expect(reloaded.sensitivity, 0.7);
      expect(reloaded.briefingSeen, isTrue);
      expect(reloaded.sessions.single.excludedCount, 2);
      expect(reloaded.sessions.single.score, 14);
      reloaded.restoreAllExcludedEvents(_night.id);
      await reloaded.flushForTest();
      final raw = jsonDecode(await history.readAsString()) as Map<String, dynamic>;
      expect(raw['sessions'], [_night.toJson()]);
      expect(raw['pro'], isTrue);
    });

    test('uses inclusive rhythm bounds and strict length and peak limits', () {
      SnoreEvent event(int start, {int length = 699, double peak = -28}) =>
          SnoreEvent(startMs: start, durationMs: length, peakDb: peak, avgDb: -35);
      final s = _night.copyWith(events: [
        event(0),
        event(1499),
        event(2999),
        event(10999),
        event(19000, length: 700),
        event(30000, length: 700, peak: -28.1),
      ]);
      expect(s.lowConfidenceIndices, {0, 5});
      expect(s.rhythmicCount, 3);
      expect(s.copyWith(events: [event(0)]).lowConfidenceIndices, {0});
      expect(s.copyWith(events: []).lowConfidenceIndices, isEmpty);
    });

    test('bulk and single edits update all metrics without losing events', () {
      final store = AutoSnoreStore()..sessions.add(_night);
      addTearDown(store.dispose);
      var changes = 0;
      store.addListener(() => changes++);
      SleepSession current() => store.sessionById(_night.id)!;
      expect(_night.lowConfidenceIndices, {2, 3});
      expect(_night.score, 27);
      expect(_night.band, SnoreBand.moderate);
      expect(_night.snoreIndexPerHour, 48);
      expect(_night.snorePercent, 1.5);

      store.toggleEventExcluded(_night.id, 2);
      expect(current().events[2].excluded, isTrue);
      expect(current().snoreCount, 3);
      expect(current().loudest!.peakDb, -20);
      expect(store.excludeLowConfidenceEvents(_night.id), 1);
      expect(store.excludeLowConfidenceEvents(_night.id), 0);
      expect(changes, 2);
      final filtered = SleepSession.fromJson(current().toJson());
      expect(filtered.events, hasLength(4));
      expect(filtered.excludedCount, 2);
      expect(filtered.lowConfidenceIndices, {2, 3});
      expect(filtered.snoreCount, 2);
      expect(filtered.totalSnoreMs, 3000);
      expect(filtered.snoreIndexPerHour, 24);
      expect(filtered.snorePercent, 1);
      expect(filtered.score, 14);
      expect(filtered.band, SnoreBand.mild);
      expect(filtered.rhythmicCount, 2);
      expect(filtered.activeSession.events, hasLength(2));
      expect(filtered.listenedMs, 300000);
      expect(filtered.endedEarly, isTrue);
      expect(filtered.sensitivity, 0.8);

      store.toggleEventExcluded(_night.id, 0);
      expect(current().rhythmicCount, 0);
      expect(current().lowConfidenceIndices, {2, 3});
      store.toggleEventExcluded(_night.id, 1);
      expect(current().loudest, isNull);
      expect(current().score, 0);
      store.toggleEventExcluded(_night.id, 0);
      expect(current().snoreCount, 1);
      store.restoreAllExcludedEvents(_night.id);
      expect(current().toJson(), _night.toJson());
      expect(current().snoreCount, 4);
      expect(current().snorePercent, 1.5);
      expect(current().snoreIndexPerHour, 48);
      expect(current().score, 27);
      store.restoreAllExcludedEvents(_night.id);
      store.toggleEventExcluded(_night.id, 4);
      expect(store.excludeLowConfidenceEvents('missing'), 0);
      expect(changes, 6);
    });
  });

  group('Morning report', () {
    Future<void> showReport(WidgetTester tester, SleepSession session) async {
      tester.view.physicalSize = const Size(440, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = AutoSnoreStore()..sessions.add(session);
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: ReportScreen(session: session, store: store),
      ));
    }

    testWidgets('filtering and restoring updates the report and ridge', (tester) async {
      await showReport(tester, _night);
      int score() => tester.widget<ScoreRing>(find.byType(ScoreRing)).score;
      int spikes() => tester.widget<NightRidge>(find.byType(NightRidge)).session.events.length;
      expect(score(), 27);
      expect(spikes(), 4);
      await tester.tap(find.text('Mark noise').first);
      await tester.pump();
      expect(spikes(), 3);
      expect(find.text('Restore'), findsOneWidget);
      await tester.tap(find.text('Filter likely room noise'));
      await tester.pump();
      expect(score(), 14);
      expect(spikes(), 2);
      expect(find.text('2 / 24.0 per h'), findsOneWidget);
      expect(find.text('3s · 1.0%'), findsOneWidget);
      expect(find.text('Filter likely room noise'), findsNothing);
      await tester.tap(find.text('Review all'));
      await tester.pumpAndSettle();
      expect(find.text('Likely room noise'), findsNWidgets(2));
      expect(find.text('Restore'), findsNWidgets(2));
      await tester.tap(find.text('Restore excluded'));
      await tester.pump();
      expect(find.text('Mark noise'), findsNWidgets(4));
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(score(), 27);
      expect(spikes(), 4);
    });

    testWidgets('an empty interrupted night is distinct from a quiet night', (tester) async {
      await showReport(tester, _night.copyWith(events: []));
      expect(find.textContaining('the mic had a gap (1m)'), findsOneWidget);
      expect(find.textContaining('A quiet night'), findsNothing);
      expect(find.textContaining('No mic gaps'), findsNothing);
      await showReport(tester, const SleepSession(
        id: 'continuous', startMs: 0, endMs: 360000, events: [],
      ));
      expect(find.text('Continuous listening · No mic gaps'), findsOneWidget);
      expect(find.textContaining('A quiet night'), findsOneWidget);
    });
  });

  group('Recording readiness and session lock', () {
    setUp(RecordingController.resetSessionLockForTest);
    tearDown(RecordingController.resetSessionLockForTest);

    test('rejects overlapping starts and releases ownership after stop', () async {
      final gate = Completer<void>();
      final first = _TestController(ready: gate);
      final second = _TestController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      final starting = first.start();
      expect(await first.start(), isFalse);
      expect(await second.start(), isFalse);
      gate.complete();
      expect(await starting, isTrue);
      expect(await second.start(), isFalse);
      expect(first.opens, 1);
      expect(second.opens, 0);
      final stopping = first.stop();
      expect(await second.start(), isFalse);
      expect(await stopping, isNotNull);
      expect(await second.start(), isTrue);
      expect(second.opens, 1);
      await second.stop();
    });

    test('a failed stream open releases ownership', () async {
      final gate = Completer<void>();
      final first = _TestController(ready: gate);
      final second = _TestController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      final starting = first.start();
      gate.completeError(StateError('mic unavailable'));
      expect(await starting, isFalse);
      expect(await second.start(), isTrue);
      await second.stop();
    });

    Future<void> mount(WidgetTester tester, _TestController engine, AutoSnoreStore store) async {
      RecordingScreen.debugControllerFactory = (_) => engine;
      addTearDown(() {
        RecordingScreen.debugControllerFactory = null;
      });
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: RecordingScreen(store: store),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('unwritable storage stops before opening the mic', (tester) async {
      final engine = _TestController(writable: false);
      final store = _CheckpointStore();
      await mount(tester, engine, store);
      expect(find.textContaining('Free up storage space'), findsOneWidget);
      expect(engine.opens, 0);
      expect(store.writes, 0);
    });

    testWidgets('checkpoints immediately, every five events and every minute', (tester) async {
      final engine = _TestController();
      final store = _CheckpointStore();
      await mount(tester, engine, store);
      expect(store.writes, 1);
      expect(store.inProgress!.endedEarly, isTrue);
      engine.reportEvents(4);
      expect(store.writes, 1);
      engine.reportEvents(5);
      engine.reportEvents(5);
      expect(store.writes, 2);
      engine.reportEvents(10);
      expect(store.writes, 3);
      await tester.pump(const Duration(minutes: 1));
      expect(store.writes, 4);
      engine.elapsedMs += const Duration(minutes: 2).inMilliseconds;
      engine.reportEvents(11);
      expect(store.writes, 5);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
