import 'package:flutter/material.dart';

import '../core/day_change.dart';
import 'store.dart';
import 'tool_module.dart';
import 'ui/home_screen.dart';

/// Remcard: offline spaced-repetition flashcards. The store is created once
/// and shared across screens; the UI lives in ui/ (redesign 2026-12).
class RemcardTool extends ToolModule {
  RemcardTool() {
    ready = store.load();
    dayChange.start();
  }

  late final Future<void> ready;
  final RemcardStore store = RemcardStore();

  /// Re-derives "due today" at midnight and when the app comes back to the
  /// foreground on a new day — otherwise an app left open overnight keeps
  /// saying "all caught up" about yesterday.
  final DayChangeNotifier dayChange = DayChangeNotifier();

  @override
  Widget buildHome(BuildContext context) => HomeScreen(store: store, dayChange: dayChange);
}
