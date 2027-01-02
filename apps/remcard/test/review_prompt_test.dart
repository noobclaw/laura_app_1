import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:remcard/core/review_prompt.dart';

/// Points `review.json` at a throwaway directory so the counter runs against
/// a real file without touching the machine's own Documents folder.
class _TempDocs extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _TempDocs(this.dir);
  final Directory dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => dir.path;
}

/// Count review requests after completed sessions using a temporary store.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('remcard_review_');
    PathProviderPlatform.instance = _TempDocs(tmp);
  });
  tearDown(() async {
    ReviewPrompt.requestOverride = null;
    await tmp.delete(recursive: true);
  });

  /// Check the persisted action count before the next call.
  Future<void> settle(int count) async {
    final f = File('${tmp.path}/review.json');
    for (var i = 0; i < 200; i++) {
      if (await f.exists()) {
        try {
          final json = jsonDecode(await f.readAsString());
          if (json['count'] == count) return;
        } catch (_) {
          // Mid-rename; try again.
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('review.json never reached count=$count');
  }

  test('asks on the first completed session and waits 30 days', () async {
    var requests = 0;
    ReviewPrompt.requestOverride = () async => requests++;
    final file = File('${tmp.path}/review.json');

    Future<void> setDaysSinceAsk(int days) async {
      final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      saved['lastAskMs'] =
          DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
      await file.writeAsString(jsonEncode(saved));
    }

    await ReviewPrompt.noteCoreAction();
    expect(requests, 1, reason: 'first action must prompt exactly once');
    await settle(0);

    await ReviewPrompt.noteCoreAction();
    expect(requests, 1, reason: 'second action is inside the cooldown');
    await settle(1);

    await setDaysSinceAsk(29);
    await ReviewPrompt.noteCoreAction();
    expect(requests, 1, reason: 'the 30-day cooldown is still active');
    await settle(2);

    await setDaysSinceAsk(30);
    await ReviewPrompt.noteCoreAction();
    expect(requests, 2, reason: 'the first action after 30 days prompts again');
    await settle(0);
  });
}
