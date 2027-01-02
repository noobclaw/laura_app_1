import 'dart:async';

import 'package:goldenscout/core/l10n.dart';
import 'package:goldenscout/core/play_subscription.dart';
import 'package:goldenscout/core/purchase.dart';
import 'package:goldenscout/tool/app_theme.dart';
import 'package:goldenscout/tool/location_store.dart';
import 'package:goldenscout/tool/ui/paywall_screen.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart' as play;
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

const _productId = 'com.coinnaut.goldenscout.pro_yearly';

class _FakeBackend implements PurchaseBackend {
  final _events = StreamController<List<PurchaseDetails>>.broadcast();
  final queries = <Set<String>>[];
  final completed = <PurchaseDetails>[];
  List<ProductDetails> products = _offers(r'NT$130.00');
  bool offline = false;
  bool publishInventory = true;
  String? selectedToken;
  int restoreCalls = 0;
  int buyCalls = 0;
  String? boughtProductId;
  List<PurchaseDetails> restoreQueue = [];
  List<PurchaseDetails> buyResults = [];
  Completer<void>? buyGate;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _events.stream;

  void emit(PurchaseDetails purchase) => _events.add([purchase]);

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async {
    queries.add(Set.of(ids));
    return ProductDetailsResponse(productDetails: products, notFoundIDs: []);
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    selectedToken = (purchaseParam.productDetails as GooglePlayProductDetails).offerToken;
    buyCalls++;
    boughtProductId = purchaseParam.productDetails.id;
    await buyGate?.future;
    _events.add(buyResults);
    return true;
  }

  @override
  Future<void> restorePurchases() async {
    restoreCalls++;
    if (offline) throw StateError('Store unavailable');
    if (publishInventory) _events.add(restoreQueue);
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completed.add(purchase);
  }

  Future<void> close() => _events.close();
}

PurchaseDetails _purchase(
  PurchaseStatus status, {
  String id = _productId,
  bool needsCompletion = true,
  IAPError? error,
}) =>
    PurchaseDetails(
      productID: id,
      verificationData: PurchaseVerificationData(
        localVerificationData: '',
        serverVerificationData: '',
        source: 'test',
      ),
      transactionDate: null,
      status: status,
    )
      ..pendingCompletePurchase = needsCompletion
      ..error = error;

Future<void> _flushEvents() => Future<void>.delayed(Duration.zero);

List<GooglePlayProductDetails> _offers(String price, {bool trial = false}) {
  final annual = play.PricingPhaseWrapper(
    billingCycleCount: 0,
    billingPeriod: 'P1Y',
    formattedPrice: price,
    priceAmountMicros: 9990000,
    priceCurrencyCode: 'USD',
    recurrenceMode: play.RecurrenceMode.infiniteRecurring,
  );
  return GooglePlayProductDetails.fromProductDetails(play.ProductDetailsWrapper(
    productId: kPlayProductId,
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
      packageName: 'com.coinnaut.goldenscout',
      purchaseTime: 1,
      purchaseToken: 'test',
      signature: '',
      products: const [kPlayProductId],
      isAutoRenewing: false,
      originalJson: '{}',
      isAcknowledged: false,
      purchaseState: state,
    )).single..status = PurchaseStatus.restored;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final ps = PurchaseService.instance as PlayPurchaseService;
  late _FakeBackend backend;
  late int unlocks;

  Future<void> init() => ps.init(
        onUnlocked: () => unlocks++,
        isPro: () => unlocks > 0,
      );

  setUp(() {
    AppLanguage.override.value = 'en';
    backend = _FakeBackend();
    unlocks = 0;
    ps.backendOverride = backend;
    ps.retryDelaysSeconds = [];
    ps.restoreSettleDelay = Duration.zero;
    ps.restoreTimeout = const Duration(seconds: 1);
  });

  tearDown(() async {
    AppLanguage.override.value = null;
    ps.dispose();
    debugDefaultTargetPlatformOverride = null;
    await backend.close();
  });

  testWidgets('trial terms wrap and update when eligibility changes', (tester) async {
    final price = ValueNotifier<String?>(r'$9.99');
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
    expect(find.text(r'7-day free trial, then $9.99 / year'), findsOneWidget);
    expect(find.textContaining('Cancel anytime'), findsOneWidget);
    trial.value = false;
    await tester.pump();
    expect(find.text(r'$9.99 / year'), findsOneWidget);
    expect(find.textContaining('free trial'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('eligible week uses its own token and displays the paid annual phase', () async {
    backend.products = _offers(r'$9.99', trial: true);
    await ps.init(onUnlocked: () {});
    await Future<void>.delayed(Duration.zero);
    expect(ps.price.value, r'$9.99');
    expect(ps.hasFreeTrial.value, isTrue);
    await ps.buyPro();
    expect(backend.selectedToken, 'week');
  });

  test('a lost trial requires a fresh tap on the updated annual price', () async {
    backend.products = _offers(r'$9.99', trial: true);
    await ps.init(onUnlocked: () {});
    await Future<void>.delayed(Duration.zero);
    backend.products = _offers(r'$9.99');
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

  test('queries the Pro SKU and exposes its localized price', () async {
    await init();
    expect(kPlayProductId, _productId);
    expect(backend.queries, [
      {_productId},
    ]);
    expect(ps.price.value, r'NT$130.00');
  });

  testWidgets('paywall uses store price and closes after purchase', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final store = LocationStore();
    addTearDown(store.dispose);
    final purchase = _purchase(PurchaseStatus.purchased);
    backend.buyResults = [purchase];
    final gate = Completer<void>();
    backend.buyGate = gate;
    await init();

    try {
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(Brightness.light),
        builder: (_, child) => PurchaseNotices(child: child),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPaywall(context, store),
              child: const Text('Open paywall'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open paywall'));
      await tester.pumpAndSettle();
      final unlock = find.text('Subscribe');
      await tester.scrollUntilVisible(
        unlock,
        120,
        scrollable: find.byType(Scrollable),
      );
      expect(find.text(r'NT$130.00 / year'), findsOneWidget);
      await tester.ensureVisible(unlock);
      await tester.pumpAndSettle();
      await tester.tap(unlock);
      await tester.pump();
      expect(ps.buying.value, isTrue);
      await tester.tap(unlock);
      expect(backend.buyCalls, 1);

      gate.complete();
      await tester.pumpAndSettle();
      expect(backend.boughtProductId, _productId);
      expect(backend.selectedToken, 'annual');
      expect(unlocks, 1);
      expect(backend.completed, [purchase]);
      expect(ps.buying.value, isFalse);
      expect(find.byType(PaywallScreen), findsNothing);
      expect(find.text('Open paywall'), findsOneWidget);
    } finally {
      if (!gate.isCompleted) gate.complete();
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('reports cancellation from both store status and billing code', () async {
    await init();
    await _flushEvents();
    for (final purchase in [
      _purchase(PurchaseStatus.canceled, id: '', needsCompletion: false),
      _purchase(
        PurchaseStatus.error,
        needsCompletion: false,
        error: IAPError(source: 'test', code: 'user_cancelled', message: ''),
      ),
    ]) {
      ps.notice.value = null;
      backend.emit(purchase);
      await _flushEvents();
      expect(ps.notice.value, 'Purchase canceled');
      expect(unlocks, 0);
    }
  });

  test('pending does not complete or unlock until purchased', () async {
    await init();
    await _flushEvents();
    backend.emit(_purchase(PurchaseStatus.pending));
    await _flushEvents();
    expect(ps.notice.value, 'Waiting for payment confirmation…');
    expect(backend.completed, isEmpty);
    expect(unlocks, 0);

    final purchase = _purchase(PurchaseStatus.purchased);
    backend.emit(purchase);
    await _flushEvents();
    expect(backend.completed, [purchase]);
    expect(unlocks, 1);
    expect(ps.notice.value, 'Pro unlocked — thank you!');
  });

  test('Android startup recovers Pro after a reinstall', () async {
    final priorPurchase = _purchase(PurchaseStatus.restored);
    backend.restoreQueue = [priorPurchase];
    await init();
    await _flushEvents();
    expect(backend.restoreCalls, 1);
    expect(backend.completed, [priorPurchase]);
    expect(unlocks, 1);
    expect(ps.restoring.value, isFalse);
  });

  test('Android startup suppresses repeated notices for an existing Pro user',
      () async {
    unlocks = 1;
    backend.restoreQueue = [_purchase(PurchaseStatus.restored)];
    await init();
    await _flushEvents();
    expect(backend.restoreCalls, 1);
    expect(ps.notice.value, isNull);
  });

  test('manual restore reports an empty account', () async {
    await init();
    await _flushEvents();
    expect(ps.notice.value, isNull);
    await ps.restore();
    expect(backend.restoreCalls, 2);
    expect(ps.notice.value, 'No previous purchase was found for this store account');
    expect(ps.restoring.value, isFalse);
  });

  test('manual restore preserves a pending payment message', () async {
    await init();
    await _flushEvents();
    backend.restoreQueue = [_purchase(PurchaseStatus.pending)];
    await ps.restore();
    expect(ps.notice.value, 'Waiting for payment confirmation…');
    expect(backend.completed, isEmpty);
    expect(unlocks, 0);
  });

  test('already-owned purchase automatically restores Pro', () async {
    await init();
    await _flushEvents();
    backend.restoreQueue = [_purchase(PurchaseStatus.restored)];
    backend.buyResults = [
      _purchase(
        PurchaseStatus.error,
        needsCompletion: false,
        error: IAPError(
          source: 'test',
          code: 'purchase_error',
          message: 'BillingResponse.itemAlreadyOwned',
        ),
      ),
    ];
    await ps.buyPro();
    await _flushEvents();
    expect(backend.restoreCalls, 2);
    expect(unlocks, 1);
    expect(ps.notice.value, 'Pro restored — welcome back!');
  });

  test('incomplete or failed inventory preserves cached access', () async {
    var pro = true;
    backend.publishInventory = false;
    await ps.init(onUnlocked: () => pro = true, onRevoked: () => pro = false);
    await _flushEvents();
    expect(pro, isTrue);
    await ps.restore();
    expect(pro, isTrue);
    backend.publishInventory = true;
    backend.restoreQueue = [_purchase(PurchaseStatus.error, id: '')];
    await ps.restore();
    expect(pro, isTrue);
    backend.restoreQueue = [_purchase(PurchaseStatus.restored, id: 'other')];
    await ps.restore();
    expect(pro, isFalse);
  });

  test('Play terms and StoreKit terms stay separate in all ten languages', () {
    expect(kProProductId, 'com.noobclaw.goldenscout.pro_unlock');
    expect(annualPrice(null), r'$9.99 / year');
    expect(manageUrl, 'https://play.google.com/store/account/subscriptions?sku=$_productId&package=com.coinnaut.goldenscout');
    expect(AppLanguage.choices, hasLength(10));
    for (final language in AppLanguage.choices) {
      AppLanguage.override.value = language;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(PurchaseService.instance, isNot(isA<PlayPurchaseService>()));
      expect(termsText(), contains('stdeula'));
      expect(termsText(), isNot(contains('Google Play')));
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(PurchaseService.instance, same(ps));
      expect(termsText(), contains('Google Play'));
      expect(termsText(), isNot(contains('Apple')));
      expect(renewalTerms, contains('Google Play'));
      expect(manageLabel, isNotEmpty);
    }
  });
}
