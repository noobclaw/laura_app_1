import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/branding.dart';
import 'core/l10n.dart';
import 'core/play_subscription.dart';
import 'core/purchase.dart';
import 'tool/app_theme.dart';
import 'tool/goldenscout_tool.dart';

/// The one line a generated app changes to plug in its tool. Typed as the
/// concrete tool (not `ToolModule`) so the purchase wiring can reach its store.
final GoldenscoutTool tool = GoldenscoutTool();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // iPhone, portrait only (the dial, compass and tab bar are laid out for it).
  await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
  // Read cached access before Play can confirm an empty inventory.
  if (usesGooglePlay) {
    await tool.ready;
    PurchaseService.instance.init(
      onUnlocked: tool.store.unlockPro,
      onRevoked: tool.store.revokePro,
      isPro: () => tool.store.pro,
    );
  } else {
    PurchaseService.instance.init(onUnlocked: () => tool.store.unlockPro());
  }
  await AppLanguage.load();
  runApp(const ShellApp());
}

class ShellApp extends StatelessWidget {
  const ShellApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: AppLanguage.override,
      // A new key per language rebuilds the whole tree so every tr()
      // string and Material widget switches at once.
      builder: (context, code, _) => MaterialApp(
        key: ValueKey('lang-$code'),
        locale: AppLanguage.locale,
        title: Branding.appName,
        debugShowCheckedModeBanner: false,
        // System widgets (date/time pickers, tooltips…) follow the device
        // language; our own strings do too via core/l10n.dart `tr()`.
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: AppLanguage.supportedLocales,
        theme: buildAppTheme(Brightness.light),
        darkTheme: buildAppTheme(Brightness.dark),
        // Purchase results surface as snackbars on whatever screen is open.
        builder: (_, child) => PurchaseNotices(child: child),
        home: const _HomeScaffold(),
      ),
    );
  }
}

class _HomeScaffold extends StatelessWidget {
  const _HomeScaffold();

  @override
  Widget build(BuildContext context) => tool.buildHome(context);
}
