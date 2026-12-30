import 'dart:convert';
import 'dart:io';

import 'package:astropile/core/review_prompt.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Count review requests using a mocked documents directory.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('review_prompt_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => tmp.path);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    ReviewPrompt.requestOverride = null;
    tmp.deleteSync(recursive: true);
  });

  /// Check the persisted action count before the next call.
  Future<void> expectStored(int count) async {
    final f = File('${tmp.path}/review.json');
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (DateTime.now().isBefore(deadline)) {
      if (f.existsSync()) {
        try {
          final json = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
          if (json['count'] == count) return;
        } catch (_) {
          // Mid-rename or torn read; try again.
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('review.json never reached count=$count');
  }

  test('asks on the first core action and waits 30 days', () async {
    var asks = 0;
    ReviewPrompt.requestOverride = () async => asks++;
    final file = File('${tmp.path}/review.json');

    Future<void> setDaysSinceAsk(int days) async {
      final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      saved['lastAskMs'] =
          DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
      await file.writeAsString(jsonEncode(saved));
    }

    await ReviewPrompt.noteCoreAction();
    expect(asks, 1, reason: 'first action must prompt exactly once');
    await expectStored(0);

    await ReviewPrompt.noteCoreAction();
    expect(asks, 1, reason: 'second action is inside the cooldown');
    await expectStored(1);

    await setDaysSinceAsk(29);
    await ReviewPrompt.noteCoreAction();
    expect(asks, 1, reason: 'the 30-day cooldown is still active');
    await expectStored(2);

    await setDaysSinceAsk(30);
    await ReviewPrompt.noteCoreAction();
    expect(asks, 2, reason: 'the first action after 30 days prompts again');
    await expectStored(0);
  });
}
