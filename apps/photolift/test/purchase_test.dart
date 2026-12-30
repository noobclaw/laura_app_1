import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart' as play;
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:photolift/core/l10n.dart';
import 'package:photolift/core/play_subscription.dart';
import 'package:photolift/core/purchase.dart';
import 'package:photolift/tool/app_theme.dart';
import 'package:photolift/tool/pro.dart';
import 'package:photolift/tool/store.dart';

class FakePlayBillingBackend implements PurchaseBackend {
  final StreamController<List<PurchaseDetails>> controller =
      StreamController<List<PurchaseDetails>>.broadcast();

  bool available = true;
  List<ProductDetails> products = <ProductDetails>[];
  List<PurchaseDetails> restoreQueue = <PurchaseDetails>[];
  List<PurchaseDetails> completed = <PurchaseDetails>[];
  List<PurchaseParam> buyCalls = <PurchaseParam>[];
  int queryCalls = 0;
  bool offline = false;
  String? selectedToken;
  int restoreCalls = 0;
  bool launchResult = true;

  void Function(PurchaseParam param)? onBuy;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async {
    queryCalls++;
    final found =
        products.where((p) => identifiers.contains(p.id)).toList();
    final missing = identifiers
        .where((id) => !found.any((p) => p.id == id))
        .toList();
    return ProductDetailsResponse(
      productDetails: found,
      notFoundIDs: missing,
    );
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    selectedToken = (purchaseParam.productDetails as GooglePlayProductDetails).offerToken;
    buyCalls.add(purchaseParam);
    onBuy?.call(purchaseParam);
    return launchResult;
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    restoreCalls++;
    if (offline) throw StateError('Store unavailable');
    controller.add(List<PurchaseDetails>.from(restoreQueue));
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completed.add(purchase);
  }

  Future<void> close() => controller.close();
}

ProductDetails _playProduct({
  String id = kProProductId,
  String price = 'NT\$220.00',
}) {
  if (id == kProProductId) return _offers(price).single;
  return ProductDetails(
    id: id,
    title: 'PixelLift Pro',
    description: 'Unlock PixelLift Pro',
    price: price,
    rawPrice: 220.0,
    currencyCode: 'TWD',
    currencySymbol: 'NT\$',
  );
}

PurchaseDetails _playPurchase({
  required PurchaseStatus status,
  String productId = kProProductId,
  bool pendingComplete = true,
  IAPError? error,
}) {
  final p = PurchaseDetails(
    purchaseID: 'GPA.3312-4921-8810-40001',
    productID: productId,
    verificationData: PurchaseVerificationData(
      localVerificationData: '{"productId":"$productId"}',
      serverVerificationData: 'play-purchase-token',
      source: 'google_play',
    ),
    transactionDate: '1796980000000',
    status: status,
  )..pendingCompletePurchase = pendingComplete;
  if (error != null) p.error = error;
  return p;
}

Future<void> _withPlatform(
  TargetPlatform platform,
  Future<void> Function() body,
) async {
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

List<GooglePlayProductDetails> _offers(String price, {bool trial = false}) {
  final annual = play.PricingPhaseWrapper(
    billingCycleCount: 0,
    billingPeriod: 'P1Y',
    formattedPrice: price,
    priceAmountMicros: 12990000,
    priceCurrencyCode: 'USD',
    recurrenceMode: play.RecurrenceMode.infiniteRecurring,
  );
  return GooglePlayProductDetails.fromProductDetails(play.ProductDetailsWrapper(
    productId: kProProductId,
    productType: play.ProductType.subs,
    name: 'Pro',
    title: 'Pro',
    description: 'Annual subscription',
    subscriptionOfferDetails: [
      play.SubscriptionOfferDetailsWrapper(
        basePlanId: 'yearly',
        offerTags: const [],
        offerIdToken: 'annual',
        pricingPhases: [annual],
      ),
      if (trial)
        play.SubscriptionOfferDetailsWrapper(
          basePlanId: 'yearly',
          offerTags: const [],
          offerId: 'trial',
          offerIdToken: 'week',
          pricingPhases: [
            const play.PricingPhaseWrapper(
              billingCycleCount: 1,
              billingPeriod: 'P1W',
              formattedPrice: 'Free',
              priceAmountMicros: 0,
              priceCurrencyCode: 'USD',
              recurrenceMode: play.RecurrenceMode.finiteRecurring,
            ),
            annual,
          ],
        ),
    ],
  ));
}

GooglePlayPurchaseDetails _restoredOrder(play.PurchaseStateWrapper state) =>
    GooglePlayPurchaseDetails.fromPurchase(play.PurchaseWrapper(
      orderId: 'test',
      packageName: 'com.coinnaut.photolift',
      purchaseTime: 1,
      purchaseToken: 'test',
      signature: '',
      products: const [kProProductId],
      isAutoRenewing: false,
      originalJson: '{}',
      isAcknowledged: false,
      purchaseState: state,
    )).single..status = PurchaseStatus.restored;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakePlayBillingBackend backend;
  final ps = PurchaseService.instance;

  setUp(() async {
    ps.dispose();
    backend = FakePlayBillingBackend();
    ps.backendOverride = backend;
    ps.retryDelaysSeconds = const [0];
    ps.restoreSettleDelay = const Duration(milliseconds: 20);
    ps.restoreTimeout = const Duration(seconds: 2);
    AppLanguage.override.value = 'en';
  });

  tearDown(() async {
    ps.dispose();
    await backend.close();
  });

  testWidgets('trial terms wrap and update when eligibility changes', (tester) async {
    final price = ValueNotifier<String?>(r'$12.99');
    final trial = ValueNotifier(true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 280,
            child: PlaySubscription(price: price, trial: trial,
                ink: Colors.black, muted: Colors.black87),
          ),
        ),
      ),
    ));
    expect(find.text(r'7-day free trial, then $12.99 / year'), findsOneWidget);
    expect(find.textContaining('24 hours'), findsOneWidget);
    trial.value = false;
    await tester.pump();
    expect(find.text(r'$12.99 / year'), findsOneWidget);
    expect(find.textContaining('free trial'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('eligible week uses its own token and displays the paid annual phase', () async {
    backend.products = _offers(r'$12.99', trial: true);
    await ps.init(onUnlocked: () {});
    await Future<void>.delayed(Duration.zero);
    expect(ps.price.value, r'$12.99');
    expect(ps.hasFreeTrial.value, isTrue);
    await ps.buyPro();
    expect(backend.selectedToken, 'week');
  });

  test('a lost trial requires a fresh tap on the updated annual price', () async {
    backend.products = _offers(r'$12.99', trial: true);
    await ps.init(onUnlocked: () {});
    await Future<void>.delayed(Duration.zero);
    backend.products = _offers(r'$12.99');
    await ps.buyPro();
    expect(ps.hasFreeTrial.value, isFalse);
    expect(backend.selectedToken, isNull);
    await ps.buyPro();
    expect(backend.selectedToken, 'annual');
  });

  test('expired Android subscription is revoked on startup and manual restore', () async {
    var pro = true;
    await ps.init(onUnlocked: () => pro = true, isPro: () => pro,
        onRevoked: () => pro = false);
    await Future<void>.delayed(Duration.zero);
    expect(pro, isFalse);
    backend.restoreQueue = [_restoredOrder(play.PurchaseStateWrapper.purchased)];
    await ps.restore();
    expect(pro, isTrue);
    expect(backend.completed, hasLength(1));
    backend.restoreQueue = [];
    await ps.restore();
    expect(pro, isFalse);
  });

  test('failed sync and restored pending orders neither revoke nor grant', () async {
    var changes = 0;
    backend.offline = true;
    await ps.init(onUnlocked: () => changes++, isPro: () => true,
        onRevoked: () => changes++);
    await Future<void>.delayed(Duration.zero);
    expect(changes, 0);
    backend.offline = false;
    backend.restoreQueue = [_restoredOrder(play.PurchaseStateWrapper.pending)];
    await ps.restore();
    expect(changes, 0);
    expect(backend.completed, isEmpty);
  });

  test('queries Google Play product ID and loads localized price', () async {
    await _withPlatform(TargetPlatform.android, () async {
      backend.products = [_playProduct(price: '€6,99')];
      var unlocked = false;

      await ps.init(onUnlocked: () => unlocked = true, isPro: () => unlocked);

      expect(kProProductId, 'com.coinnaut.photolift.pro_yearly');
      expect(backend.queryCalls, 1);
      expect(ps.price.value, '€6,99');
      expect(backend.restoreCalls, 1);
      expect(unlocked, isFalse);
      expect(ps.notice.value, isNull);
    });
  });

  testWidgets(
    'paywall renders localized Google Play price, unlocks on purchase, acknowledges, and auto-closes',
    (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await _withPlatform(TargetPlatform.android, () async {
        try {
          backend.products = [_playProduct(price: 'NT\$220.00')];
          final store = PhotoLiftStore()..loaded = true;

          await ps.init(
            onUnlocked: store.unlockPro,
            isPro: () => store.pro,
          );

          backend.onBuy = (_) {
            backend.controller.add([
              _playPurchase(
                status: PurchaseStatus.purchased,
                pendingComplete: true,
              ),
            ]);
          };

          await tester.pumpWidget(
            MaterialApp(
              theme: buildAppTheme(Brightness.light),
              builder: (_, child) => PurchaseNotices(child: child),
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => showProSheet(ctx, store: store),
                      child: const Text('Open Paywall'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Open Paywall'));
          await tester.pumpAndSettle();

          expect(find.byType(PaywallScreen), findsOneWidget);
          await tester.scrollUntilVisible(
            find.text('Subscribe'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.text('NT\$220.00 / year'), findsOneWidget);
          expect(termsText(), contains('Google Play'));
          expect(termsText(), isNot(contains('stdeula')));
          expect(store.canStart(scale: 4), isFalse);

          await tester.tap(find.text('Subscribe'));
          await tester.pumpAndSettle();

          expect(backend.buyCalls, hasLength(1));
          expect(backend.selectedToken, 'annual');
          expect(backend.buyCalls.single.productDetails.id, kProProductId);
          expect(store.pro, isTrue);
          expect(store.canStart(scale: 4), isTrue);
          expect(backend.completed, hasLength(1));
          expect(find.byType(PaywallScreen), findsNothing);
          expect(find.text('Pro unlocked — thank you!'), findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox());
        }
      });
    },
  );

  test('canceling Google Play billing sheet keeps free tier and notifies cleanly', () async {
    await _withPlatform(TargetPlatform.android, () async {
      backend.products = [_playProduct()];
      var pro = false;
      await ps.init(onUnlocked: () => pro = true, isPro: () => pro);

      backend.onBuy = (_) {
        backend.controller.add([
          _playPurchase(
            status: PurchaseStatus.canceled,
            pendingComplete: false,
          ),
        ]);
      };

      await ps.buyPro();
      await Future<void>.delayed(Duration.zero);

      expect(pro, isFalse);
      expect(ps.notice.value, 'Purchase canceled');
      expect(backend.completed, isEmpty);
    });
  });

  test('pending payment does not prematurely acknowledge or unlock until approved', () async {
    await _withPlatform(TargetPlatform.android, () async {
      backend.products = [_playProduct()];
      var pro = false;
      await ps.init(onUnlocked: () => pro = true, isPro: () => pro);

      final pendingTx = _playPurchase(
        status: PurchaseStatus.pending,
        pendingComplete: true,
      );
      backend.onBuy = (_) => backend.controller.add([pendingTx]);

      await ps.buyPro();
      await Future<void>.delayed(Duration.zero);

      expect(pro, isFalse);
      expect(ps.notice.value, 'Waiting for payment confirmation…');
      expect(backend.completed, isEmpty);

      backend.restoreQueue = [pendingTx];
      await ps.restore();
      expect(ps.notice.value, 'Waiting for payment confirmation…');
      expect(pro, isFalse);

      backend.controller.add([
        _playPurchase(
          status: PurchaseStatus.purchased,
          pendingComplete: true,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(pro, isTrue);
      expect(backend.completed, hasLength(1));
      expect(ps.notice.value, 'Pro unlocked — thank you!');
    });
  });

  test('reinstall recovery: silent Android startup, explicit restore, empty account, and itemAlreadyOwned', () async {
    await _withPlatform(TargetPlatform.android, () async {
      backend.products = [_playProduct()];

      var proAfterReinstall = false;
      backend.restoreQueue = [
        _playPurchase(
          status: PurchaseStatus.restored,
          pendingComplete: true,
        ),
      ];
      await ps.init(
        onUnlocked: () => proAfterReinstall = true,
        isPro: () => proAfterReinstall,
      );
      await Future<void>.delayed(Duration.zero);
      expect(proAfterReinstall, isTrue);
      expect(backend.completed, hasLength(1));

      ps.dispose();
      ps.backendOverride = backend;
      ps.retryDelaysSeconds = const [0];
      ps.restoreSettleDelay = const Duration(milliseconds: 20);
      backend.restoreQueue = [];
      backend.completed.clear();
      var freshPro = false;
      await ps.init(onUnlocked: () => freshPro = true, isPro: () => freshPro);

      await ps.restore();
      expect(freshPro, isFalse);
      expect(
        ps.notice.value,
        'No previous purchase was found for this store account',
      );

      backend.restoreQueue = [
        _playPurchase(
          status: PurchaseStatus.restored,
          pendingComplete: false,
        ),
      ];
      backend.onBuy = (_) {
        backend.controller.add([
          _playPurchase(
            status: PurchaseStatus.error,
            pendingComplete: false,
            error: IAPError(
              source: 'google_play',
              code: 'BillingResponse.itemAlreadyOwned',
              message: 'BillingResponse.itemAlreadyOwned',
            ),
          ),
        ]);
      };

      await ps.buyPro();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(freshPro, isTrue);
      expect(ps.notice.value, 'Pro restored — welcome back!');
    });
  });

  test('preserves iOS StoreKit behavior without silent startup restore prompt', () async {
    await _withPlatform(TargetPlatform.iOS, () async {
      backend.products = [_playProduct(id: 'com.noobclaw.photolift.pro_unlock', price: '\$6.99')];
      var pro = false;
      await ps.init(onUnlocked: () => pro = true, isPro: () => pro);

      expect(backend.restoreCalls, 0);
      expect(ps.price.value, '\$6.99');
      expect(termsText(), contains('stdeula'));
      expect(termsText(), contains('one-time purchase'));
      expect(ps.hasFreeTrial.value, isFalse);
    });
  });
}
