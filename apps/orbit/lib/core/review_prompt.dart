import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';

import 'json_file_store.dart';

/// Requests a store rating on the first completed core action.
///
/// Call [noteCoreAction] when a core action succeeds. After a request, the
/// next action at least 30 days later can trigger another request. The OS
/// decides whether to show the prompt.
///
/// State lives in `review.json` next to the app's other JSON stores, so it
/// survives updates and is wiped with the app. No network, no analytics.
class ReviewPrompt {
  ReviewPrompt._();

  static final JsonFileStore _store = JsonFileStore('review.json');
  static const int _actionsBeforeAsk = 1;
  static const Duration _cooldown = Duration(days: 30);

  /// Testing seam: swap in a fake so widget tests do not touch the platform.
  @visibleForTesting
  static Future<void> Function()? requestOverride;

  /// Record one completed core action and ask for a review if it is time.
  ///
  /// Safe to call from anywhere on the UI isolate; it never throws (a store
  /// or platform failure just means no prompt this time).
  static Future<void> noteCoreAction() async {
    try {
      final raw = await _store.read() ?? const <String, dynamic>{};
      final count = (raw['count'] as num?)?.toInt() ?? 0;
      final lastAskMs = (raw['lastAskMs'] as num?)?.toInt();
      final now = DateTime.now();
      final next = count + 1;

      final coolingDown = lastAskMs != null &&
          now.difference(DateTime.fromMillisecondsSinceEpoch(lastAskMs)) <
              _cooldown;
      final due = next >= _actionsBeforeAsk && !coolingDown;

      _store.write({
        'count': due ? 0 : next,
        'lastAskMs': due ? now.millisecondsSinceEpoch : lastAskMs,
        'v': 1,
      });
      // Wait for the queued write so back-to-back calls read a settled
      // count instead of racing the store's write queue.
      await _store.flush();

      if (!due) return;
      final request = requestOverride;
      if (request != null) {
        await request();
        return;
      }
      final review = InAppReview.instance;
      if (await review.isAvailable()) {
        await review.requestReview();
      }
    } catch (e) {
      debugPrint('review prompt skipped: $e');
    }
  }
}

/// [ReviewPrompt.noteCoreAction], but at most once per calendar day per launch:
/// for apps whose core action is "looked something up", several lookups in
/// one sitting are one use, not three.
DateTime? _lastNotedDay;
void noteCoreActionOncePerDay() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  if (_lastNotedDay == today) return;
  _lastNotedDay = today;
  unawaited(ReviewPrompt.noteCoreAction());
}
