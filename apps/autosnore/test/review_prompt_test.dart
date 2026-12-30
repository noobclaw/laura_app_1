import 'dart:convert';
import 'dart:io';

import 'package:autosnore/core/review_prompt.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Replace the native review prompt with a counter and persist its cooldown
/// in a temporary documents directory.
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

  test('asks on the first qualifying recording and waits 30 days', () async {
    var asks = 0;
    ReviewPrompt.requestOverride = () async => asks++;
    final file = File('${tmp.path}/review.json');

    await ReviewPrompt.noteCoreAction();
    expect(asks, 1);
    final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    expect(saved['count'], 0);
    expect(saved['lastAskMs'], isA<int>());

    await ReviewPrompt.noteCoreAction();
    expect(asks, 1, reason: 'second action is inside the 30-day cooldown');

    Future<void> setDaysSinceAsk(int days) async {
      saved['lastAskMs'] = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
      await file.writeAsString(jsonEncode(saved));
    }

    await setDaysSinceAsk(29);
    await ReviewPrompt.noteCoreAction();
    expect(asks, 1);
    await setDaysSinceAsk(30);
    await ReviewPrompt.noteCoreAction();
    expect(asks, 2);
  });
}
