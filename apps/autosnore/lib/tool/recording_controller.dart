import 'dart:async';
import 'dart:io' show File, Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'audio_math.dart';
import 'detector.dart';
import 'models.dart';

enum MicPermission { granted, denied, permanentlyDenied }

/// Drives a recording session end-to-end: microphone permission, the live PCM
/// stream from `record`, dBFS windowing, snore detection and the UI-facing
/// live values. Touches plugins, so the *maths* it relies on lives in the pure
/// [SnoreDetector] / [rmsDbfsPcm16] (those are unit-tested).
///
/// Android records in the foreground with the screen kept on (no foreground
/// service, so it dodges Doze/background-mic restrictions). iOS declares the
/// `audio` background mode, so the stream survives the lock screen there.
///
/// An all-night recorder's worst failure is a *silent* one: the stream stops
/// and the clock keeps running, producing a "7 h, 0 snores" report that is
/// indistinguishable from a quiet night. Three things guard against that:
/// - no audio-focus request on Android ([AudioInterruptionMode.none]) and
///   automatic resume on iOS, so a notification chime or an alarm cannot
///   pause the mic for good;
/// - a stall watchdog that notices when no PCM has arrived for a few seconds,
///   attempts a resume, and books the gap as [interruptedMs];
/// - the report shows that gap, so a night with a 40-minute hole says so.
class RecordingController extends ChangeNotifier {
  RecordingController({required this.sensitivity});

  final double sensitivity;

  static RecordingController? _activeSession;
  bool _starting = false;
  bool _disposed = false;
  bool _cancelStart = false;

  @visibleForTesting
  static void resetSessionLockForTest() => _activeSession = null;

  // Only the lock owner opens a native recorder. Synthetic streams need
  // neither a recorder platform channel nor a device wake lock.
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;
  StreamSubscription<RecordState>? _stateSub;
  Timer? _ticker;
  BytesBuilder _buf = BytesBuilder(copy: false);
  SnoreDetector? _detector;
  final List<SnoreEvent> _events = [];

  static const int _sampleRate = 16000;
  // ~200 ms of mono PCM16 → detector sample cadence.
  static const int _windowBytes = _sampleRate ~/ 5 * 2;
  static const int _windowMs = 200;

  /// No PCM for this long while [running] counts as a stall.
  static const Duration stallAfter = Duration(seconds: 5);

  bool running = false;
  double currentDb = kSilenceDb;
  int elapsedMs = 0;
  int eventCount = 0;
  int _startMs = 0;

  /// Audio time consumed so far (each processed window advances this by exactly
  /// [_windowMs]). Used to timestamp detector samples so event durations are
  /// immune to platform-channel delivery jitter (a burst of windows arriving in
  /// one callback would otherwise share a wall-clock instant → 0 ms events).
  int _audioMs = 0;

  /// Monotonic time of the last PCM chunk, for the stall watchdog.
  /// (Was wall-clock: an NTP correction or time-zone change of a few
  /// seconds faked a stall and booked the jump as an interruption.)
  int _lastChunkWallMs = 0;

  /// Monotonic clock for elapsed time and the watchdog; wall-clock is kept
  /// only for the session's start/end stamps.
  final Stopwatch _clock = Stopwatch();

  /// After this long stalled with the plugin still claiming "recording", the
  /// engine is dead underneath it (iOS route change, interruption without
  /// resume): tear the stream down and open a fresh one.
  static const Duration forceRestartAfter = Duration(seconds: 10);

  /// Milliseconds during which the stream was not delivering audio.
  int interruptedMs = 0;

  /// True while the watchdog considers the stream stalled — the recording
  /// screen shows a warning instead of a confident "listening".
  bool stalled = false;

  int _stallStartWallMs = 0;
  Future<void>? _recovery;

  /// Consecutive resume() failures before [_tryResume] gives up on resuming
  /// and restarts the stream instead. See the comment in [_tryResume].
  static const int maxResumeFailures = 3;
  int _resumeFailures = 0;

  /// Current loudness mapped to 0..1 for a live meter (−60 dBFS → 0, 0 → 1).
  double get level => ((currentDb + 60) / 60).clamp(0.0, 1.0);

  Future<MicPermission> ensurePermission() async {
    var status = await Permission.microphone.status;
    if (status.isGranted) return MicPermission.granted;
    status = await Permission.microphone.request();
    if (status.isGranted) return MicPermission.granted;
    if (status.isPermanentlyDenied) return MicPermission.permanentlyDenied;
    return MicPermission.denied;
  }

  Future<void> openSettings() => openAppSettings();

  /// Exercise the same flush and atomic rename as the checkpoint writer.
  /// The screen calls this before starting. Tests can override it.
  Future<bool> checkStorageWritable() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final path = '${dir.path}/.autosnore-probe-${DateTime.now().microsecondsSinceEpoch}';
      var probe = await File('$path.tmp').create(exclusive: true);
      try {
        await probe.writeAsString('{}', flush: true);
        probe = await probe.rename(path);
      } finally {
        await probe.delete();
      }
      return true;
    } catch (e) {
      debugPrint('Storage check failed: $e');
      return false;
    }
  }

  /// Start recording. Assumes permission is already granted. Returns false if
  /// the recorder could not start (no mic / plugin unavailable).
  Future<bool> start() async {
    if (_disposed || _starting ||
        (_activeSession != null && !identical(_activeSession, this))) {
      return false;
    }
    if (running) return true;
    // Keep ownership until shutdown has finished, including a pending
    // watchdog restart. Acquire synchronously before the first await.
    if (identical(_activeSession, this)) return false;
    _activeSession = this;
    _starting = true;
    _cancelStart = false;
    try {
      _detector = SnoreDetector(
          config: SnoreConfig(sensitivity: sensitivity, windowMs: _windowMs));
      _events.clear();
      _buf = BytesBuilder(copy: false);
      _startMs = wallNowMs();
      _clock
        ..reset()
        ..start();
      _audioMs = 0;
      _lastChunkWallMs = 0;
      interruptedMs = 0;
      stalled = false;
      currentDb = kSilenceDb;
      elapsedMs = 0;
      eventCount = 0;
      _resumeFailures = 0;

      // Android: never request audio focus, so system sounds cannot pause
      // us (the plugin default pauses on focus loss and only resumes on a
      // transient gain — a plain notification chime paused the mic for the
      // rest of the night). It also leaves the user's white-noise app alone.
      // iOS: interruptions (calls, alarms) are OS-level; let the plugin
      // resume the session automatically when they end. mixWithOthers keeps
      // the user's sleep sounds playing.
      final stream = await openStream();
      if (_cancelStart) {
        await _cleanup();
        return false;
      }
      _sub = stream.listen(_onChunk, onError: (Object e) {
        debugPrint('record stream error: $e');
      });
      _stateSub = _recorder?.onStateChanged().listen(_onState);
      // Keep the screen on so Android never backgrounds us mid-night. iOS
      // records in the background (UIBackgroundModes audio), so the phone
      // may — and should — lock there.
      if (_recorder != null && !Platform.isIOS) await WakelockPlus.enable();
      if (_cancelStart) {
        await _cleanup();
        return false;
      }
      // Refresh the elapsed clock even during long quiet stretches, and run
      // the stall watchdog on the same tick.
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
      running = true;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('RecordingController.start failed: $e');
      await _cleanup();
      return false;
    } finally {
      _starting = false;
    }
  }

  /// Wall-clock now (session start/end stamps). Overridden only by the
  /// end-to-end test, which drives a synthetic night on its own clock.
  @protected
  int wallNowMs() => DateTime.now().millisecondsSinceEpoch;

  /// Monotonic ms since [start] (elapsed time and the stall watchdog).
  @protected
  int monoNowMs() => _clock.elapsedMilliseconds;

  /// Opens the microphone PCM stream. The end-to-end test overrides it to
  /// feed synthetic PCM through the same windowing and detection path.
  @protected
  Future<Stream<Uint8List>> openStream() =>
      (_recorder ??= AudioRecorder()).startStream(_config());

  /// Brings a stalled stream back (see [_tryResume]).
  @protected
  Future<void> recoverStream() => _recovery ??= _tryResume().whenComplete(() {
        _recovery = null;
      });

  void _tick() {
    final now = monoNowMs();
    elapsedMs = now;
    final gap = now - _lastChunkWallMs;
    if (!stalled && gap > stallAfter.inMilliseconds) {
      stalled = true;
      _stallStartWallMs = _lastChunkWallMs;
      recoverStream();
    } else if (stalled) {
      // Keep nudging; the plugin's own resume may need the interruption to end.
      recoverStream();
    }
    notifyListeners();
  }

  void _onState(RecordState s) {
    if (!running) return;
    if (s == RecordState.pause || s == RecordState.stop) recoverStream();
  }

  /// Bring the stream back: resume a paused recorder, or — when the platform
  /// stopped it outright (read failure, another app seized the mic on
  /// Android) — open a fresh stream and re-attach. Neither is guaranteed to
  /// succeed; the watchdog keeps nudging and the gap is booked either way.
  Future<void> _tryResume() async {
    final recorder = _recorder;
    if (recorder == null || !running) return;
    try {
      final stalledFor = stalled ? monoNowMs() - _stallStartWallMs : 0;
      final needRestart = stalled && stalledFor > forceRestartAfter.inMilliseconds;
      final paused = await recorder.isPaused();
      if (!running) return;
      if (paused && _resumeFailures < maxResumeFailures && !needRestart) {
        // Ordinary interruption end on iOS: the plugin re-activates the
        // session itself when the system says .shouldResume, and resume()
        // just restarts the engine. But when the interruption ends WITHOUT
        // .shouldResume (a call the user took in another app, then hung up)
        // the session is never re-activated, engine.start() throws every
        // second, and the old code looped here forever — a whole night of
        // "recovering…" with nothing recorded. Count the failures and fall
        // through to a full restart, which does re-activate the session.
        try {
          await recorder.resume();
          _resumeFailures = 0;
        } catch (e) {
          _resumeFailures += 1;
          debugPrint('resume failed ($_resumeFailures): $e');
        }
      } else if (paused || (needRestart && await recorder.isRecording())) {
        // Either the plugin still says "recording" but nothing has arrived
        // for a long time (route change, ended interruption — the audio
        // engine underneath it stopped), or resume() has failed repeatedly /
        // the pause has outlived the restart window. Only a fresh stream
        // re-activates the session.
        debugPrint('recorder ${paused ? "paused" : "stalled"} ${stalledFor}ms — restarting stream');
        _resumeFailures = 0;
        await _sub?.cancel();
        try {
          await recorder.stop();
        } catch (e) {
          debugPrint('stop before restart failed: $e');
        }
        if (!running) return;
        final stream = await openStream();
        _sub = stream.listen(_onChunk, onError: (Object e) {
          debugPrint('record stream error: $e');
        });
      } else if (!await recorder.isRecording()) {
        await _sub?.cancel();
        if (!running) return;
        final stream = await openStream();
        _sub = stream.listen(_onChunk, onError: (Object e) {
          debugPrint('record stream error: $e');
        });
      }
    } catch (e) {
      debugPrint('resume failed: $e');
    }
  }

  RecordConfig _config() => RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _sampleRate,
        numChannels: 1,
        audioInterruption: Platform.isIOS
            ? AudioInterruptionMode.pauseResume
            : AudioInterruptionMode.none,
        iosConfig: const IosRecordConfig(
          categoryOptions: [IosAudioCategoryOption.mixWithOthers],
        ),
      );

  void _onChunk(Uint8List chunk) {
    if (_disposed || _cancelStart || (!running && !_starting)) return;
    final now = monoNowMs();
    if (stalled) {
      // Book the hole honestly and move the detector's clock past it so the
      // next window is not stamped inside the gap.
      final hole = now - _stallStartWallMs;
      interruptedMs += hole;
      _audioMs += hole;
      stalled = false;
      _detector?.reset();
    }
    _lastChunkWallMs = now;
    _buf.add(chunk);
    while (_buf.length >= _windowBytes) {
      final Uint8List all = _buf.takeBytes();
      final Uint8List window = Uint8List.sublistView(all, 0, _windowBytes);
      if (all.length > _windowBytes) {
        _buf.add(Uint8List.sublistView(all, _windowBytes));
      }
      _onWindow(window);
    }
  }

  void _onWindow(Uint8List window) {
    final double db = rmsDbfsPcm16(window);
    // The detector uses audio time. Display and checkpoint timing use the
    // same monotonic clock as the watchdog.
    final int tAudio = _startMs + _audioMs;
    _audioMs += _windowMs;
    currentDb = db;
    elapsedMs = monoNowMs();
    final SnoreEvent? evt = _detector?.addSample(tAudio, db);
    if (evt != null) {
      _events.add(evt);
      eventCount = _events.length;
    }
    notifyListeners();
  }

  /// Include the open part of a stall in each checkpoint without counting
  /// it twice when the microphone returns.
  SleepSession snapshotSession() => SleepSession(
        id: 'night-$_startMs',
        startMs: _startMs,
        endMs: wallNowMs(),
        sensitivity: sensitivity,
        endedEarly: true,
        interruptedMs: interruptedMs + (stalled ? monoNowMs() - _stallStartWallMs : 0),
        events: List<SnoreEvent>.from(_events),
      );

  /// Stop and return the completed session (null if nothing was recorded).
  /// [endedEarly] marks a session cut short by losing the foreground.
  Future<SleepSession?> stop({bool endedEarly = false}) async {
    if (!running) {
      if (_starting) _cancelStart = true;
      return null;
    }
    running = false;
    final int endMs = wallNowMs();
    if (stalled) interruptedMs += monoNowMs() - _stallStartWallMs;
    _clock.stop();
    final SnoreEvent? tail = _detector?.finish();
    if (tail != null) _events.add(tail);
    await _cleanup();
    if (!_disposed) notifyListeners();
    return SleepSession(
      id: 'night-$_startMs',
      startMs: _startMs,
      endMs: endMs,
      sensitivity: sensitivity,
      endedEarly: endedEarly,
      interruptedMs: interruptedMs,
      events: List<SnoreEvent>.from(_events),
    );
  }

  Future<void> _cleanup() async {
    running = false;
    _clock.stop();
    _ticker?.cancel();
    _ticker = null;
    try {
      await _recovery;
      for (final sub in [_sub, _stateSub]) {
        try {
          await sub?.cancel();
        } catch (e) {
          debugPrint('recorder subscription cleanup failed: $e');
        }
      }
      _sub = null;
      _stateSub = null;
      final recorder = _recorder;
      _recorder = null;
      if (recorder != null) {
        try {
          if (await recorder.isRecording()) await recorder.stop();
        } catch (e) {
          debugPrint('recorder stop failed: $e');
        }
        try {
          await recorder.dispose();
        } catch (e) {
          debugPrint('recorder disposal failed: $e');
        }
        if (!Platform.isIOS) {
          try {
            await WakelockPlus.disable();
          } catch (_) {}
        }
      }
    } finally {
      if (identical(_activeSession, this)) _activeSession = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelStart = true;
    // A pending start or stop already owns cleanup. Never disable another
    // recording's wake lock when a rejected controller is disposed.
    if (running) unawaited(_cleanup());
    super.dispose();
  }
}
