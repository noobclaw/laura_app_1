part of 'purchase.dart';

class _AnnualOffer {
  const _AnnualOffer(this.product, this.price, this.trial);

  final GooglePlayProductDetails product;
  final String price;
  final bool trial;

  // The plugin exposes the first phase as product.price. Keep the exact
  // indexed product for its checkout token, but show the recurring price.
  static _AnnualOffer? select(List<ProductDetails> products) {
    _AnnualOffer? base;
    for (final product in products.whereType<GooglePlayProductDetails>()) {
      if (product.id != kPlayProductId ||
          product.productDetails.productType != play.ProductType.subs) {
        continue;
      }
      final index = product.subscriptionIndex;
      final offers = product.productDetails.subscriptionOfferDetails;
      if (index == null || offers == null || index < 0 || index >= offers.length) {
        continue;
      }
      final offer = offers[index];
      final phases = offer.pricingPhases;
      if (offer.offerIdToken.trim().isEmpty || phases.isEmpty) continue;
      final annual = phases.last;
      if (annual.billingPeriod != 'P1Y' ||
          annual.recurrenceMode != play.RecurrenceMode.infiniteRecurring ||
          annual.priceAmountMicros <= 0 ||
          annual.formattedPrice.trim().isEmpty) {
        continue;
      }
      if (phases.length == 2 &&
          phases.first.priceAmountMicros == 0 &&
          phases.first.billingCycleCount == 1 &&
          const {'P7D', 'P1W'}.contains(phases.first.billingPeriod)) {
        return _AnnualOffer(product, annual.formattedPrice, true);
      }
      if (phases.length == 1) {
        base ??= _AnnualOffer(product, annual.formattedPrice, false);
      }
    }
    return base;
  }
}

abstract interface class PurchaseBackend {
  Stream<List<PurchaseDetails>> get purchaseStream;
  Future<bool> isAvailable();
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids);
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam});
  Future<void> restorePurchases();
  Future<void> completePurchase(PurchaseDetails purchase);
}

class _StoreBackend implements PurchaseBackend {
  InAppPurchase get _store => InAppPurchase.instance;
  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _store.purchaseStream;
  @override
  Future<bool> isAvailable() => _store.isAvailable();
  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) =>
      _store.queryProductDetails(ids);
  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) =>
      _store.buyNonConsumable(purchaseParam: purchaseParam);
  @override
  Future<void> restorePurchases() => _store.restorePurchases();
  @override
  Future<void> completePurchase(PurchaseDetails purchase) =>
      _store.completePurchase(purchase);
}

/// Play publishes active subscriptions on restore, including an empty batch
/// after expiry. A failed or incomplete query must leave cached access alone.
class PlayPurchaseService extends PurchaseService with WidgetsBindingObserver {
  PlayPurchaseService._();

  final buying = ValueNotifier<bool>(false);
  final restoring = ValueNotifier<bool>(false);

  static const _retryDelays = [2, 5, 10];
  static const _settleDelay = Duration(seconds: 5);
  static const _timeout = Duration(seconds: 15);

  @visibleForTesting
  PurchaseBackend? backendOverride;
  @visibleForTesting
  List<int> retryDelaysSeconds = _retryDelays;
  @visibleForTesting
  Duration restoreSettleDelay = _settleDelay;
  @visibleForTesting
  Duration restoreTimeout = _timeout;

  final PurchaseBackend _store = _StoreBackend();
  PurchaseBackend get _backend => backendOverride ?? _store;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  VoidCallback? _onUnlocked;
  bool Function()? _isPro;
  int _generation = 0;
  bool _inited = false;
  bool _available = false;
  bool _hasPendingPurchase = false;
  bool _restoreDelivered = false;
  bool _restoreSawPending = false;
  bool _restoreFailed = false;
  int _purchaseUpdates = 0;
  bool get _silentSyncing => _sync != null;
  Future<void>? _sync;
  bool _priceLoading = false;
  Timer? _priceRetry;
  DateTime? _lastPriceAttempt;
  DateTime? _lastSync;

  String get _unavailableMsg => tr(
          zh: '应用商店不可用(需要从 Google Play 安装并登录)',
          en: 'Store unavailable (install via Google Play and sign in)',
          zht: '應用程式商店無法使用（需要從 Google Play 安裝並登入）',
          ja: 'ストアを利用できません（Google Play からインストールしてサインインしてください）',
          ko: '스토어를 사용할 수 없습니다(Google Play에서 설치하고 로그인하세요)',
          de: 'Store nicht verfügbar (über Google Play installieren und anmelden)',
          fr: 'Store indisponible (installez via Google Play et connectez-vous)',
          es: 'Tienda no disponible (instala desde Google Play e inicia sesión)',
          pt: 'Loja indisponível (instale pelo Google Play e faça login)',
          it: 'Store non disponibile (installa da Google Play ed effettua l’accesso)',
        );

  VoidCallback? _onRevoked;
  bool _receivedBatch = false;

  void _beginInventory() {
    _restoreDelivered = false;
    _restoreSawPending = false;
    _restoreFailed = false;
    _receivedBatch = false;
  }

  // Android 0.5.2 marks even pending orders as restored. Check Play's
  // original state before granting access or acknowledging a transaction.
  PurchaseStatus _status(PurchaseDetails purchase) {
    if (purchase is GooglePlayPurchaseDetails &&
        purchase.status == PurchaseStatus.restored) {
      final state = purchase.billingClientPurchase.purchaseState;
      if (state == play.PurchaseStateWrapper.pending) return PurchaseStatus.pending;
      if (state != play.PurchaseStateWrapper.purchased) return PurchaseStatus.error;
    }
    return purchase.status;
  }

  void _inspectInventory(List<PurchaseDetails> batch) {
    if (!_silentSyncing && !restoring.value) return;
    // Inspect the entire batch before any asynchronous acknowledgements.
    _receivedBatch = true;
    for (final purchase in batch) {
      final status = _status(purchase);
      if (status == PurchaseStatus.error || status == PurchaseStatus.canceled) {
        _restoreFailed = true;
      }
      if (status == PurchaseStatus.pending) _restoreSawPending = true;
      if (purchase.productID == kPlayProductId &&
          (status == PurchaseStatus.purchased || status == PurchaseStatus.restored)) {
        _restoreDelivered = true;
      }
    }
  }

  void _revokeIfExpired(int generation) {
    if (!_receivedBatch || generation != _generation || _restoreFailed ||
        _restoreDelivered || _restoreSawPending) {
      return;
    }
    _hasPendingPurchase = false;
    _onRevoked?.call();
  }

  Future<void> _finishSilentInventory(int generation) async {
    // Play publishes a batch even for empty inventory. Allow delayed
    // stream implementations to settle before changing the cached flag.
    if (!_receivedBatch) await Future<void>.delayed(restoreSettleDelay);
    _revokeIfExpired(generation);
  }

  @override
  Future<void> init({
    required VoidCallback onUnlocked,
    VoidCallback? onRevoked,
    bool Function()? isPro,
  }) async {
    _onUnlocked = onUnlocked;
    _onRevoked = onRevoked;
    _isPro = isPro;
    if (_inited) return;
    _inited = true;
    WidgetsBinding.instance.addObserver(this);
    final generation = _generation;
    try {
      _sub = _backend.purchaseStream.listen(
        (purchases) => unawaited(_handlePurchases(purchases, generation)),
        onError: (Object error) {
          _restoreFailed = true;
          debugPrint('purchase stream error: $error');
        },
      );
      if (!await _checkAvailable(generation) || generation != _generation) return;
      unawaited(_syncAndroidPurchasesSilently());
      if (!_priceLoading && price.value == null) await _loadPrice(generation);
    } catch (error) {
      debugPrint('PurchaseService.init skipped: $error');
    }
  }

  Future<bool> _checkAvailable(int generation) async {
    if (generation != _generation) return false;
    if (_available) return true;
    final available = await _backend.isAvailable();
    if (generation != _generation) return false;
    return _available = available;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_inited) {
      return;
    }
    final last = _lastSync;
    if (_hasPendingPurchase || last == null ||
        DateTime.now().difference(last) >= const Duration(seconds: 10)) {
      unawaited(_syncAndroidPurchasesSilently());
    }
  }

  Future<void> _syncAndroidPurchasesSilently() async {
    if (!_inited || _silentSyncing || buying.value || restoring.value) return;
    final generation = _generation;
    _lastSync = DateTime.now();
    _sync = _runSilentSync(generation);
    try {
      await _sync;
    } catch (error) {
      debugPrint('Android purchase sync failed: $error');
    } finally {
      if (generation == _generation) _sync = null;
    }
  }

  Future<void> _runSilentSync(int generation) async {
    if (await _checkAvailable(generation).timeout(restoreTimeout) &&
        generation == _generation) {
      _beginInventory();
      await _backend.restorePurchases().timeout(restoreTimeout);
      await _finishSilentInventory(generation);
    }
  }

  Future<ProductDetails?> _queryProduct() async {
    final response = await _backend.queryProductDetails({kPlayProductId});
    if (response.error != null) return null;
    return _AnnualOffer.select(response.productDetails)?.product;
  }

  Future<void> _loadPrice(int generation, [int retry = 0]) async {
    if (generation != _generation) return;
    _priceLoading = true;
    _lastPriceAttempt = DateTime.now();
    ProductDetails? product;
    try {
      product = await _queryProduct();
    } catch (error) {
      debugPrint('price lookup failed: $error');
    }
    if (generation != _generation) return;
    if (product != null) {
      _priceLoading = false;
      _showPrice(product);
    } else if (retry < retryDelaysSeconds.length) {
      _priceRetry = Timer(Duration(seconds: retryDelaysSeconds[retry]), () {
        _priceRetry = null;
        unawaited(_loadPrice(generation, retry + 1));
      });
    } else {
      _priceLoading = false;
    }
  }

  void _showPrice(ProductDetails product) {
    final offer = _AnnualOffer.select([product]);
    if (offer == null) return;
    hasFreeTrial.value = offer.trial;
    price.value = offer.price;
  }

  @override
  Future<void> ensurePrice() async {
    if (price.value != null || _priceLoading) return;
    final last = _lastPriceAttempt;
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 20)) {
      return;
    }
    final generation = _generation;
    try {
      if (await _checkAvailable(generation) && generation == _generation &&
          !_priceLoading && price.value == null) {
        await _loadPrice(generation);
      }
    } catch (error) {
      debugPrint('ensurePrice failed: $error');
    }
  }

  Future<void> _handlePurchases(
    List<PurchaseDetails> purchases,
    int generation,
  ) async {
    if (generation != _generation) return;
    _inspectInventory(purchases);
    final silent = _silentSyncing;
    final backend = _backend;
    for (final p in purchases) {
      if (generation != _generation) return;
      // Play can deliver cancellation or errors without a purchase object.
      final unassigned = p.productID.isEmpty &&
          (p.status == PurchaseStatus.error || p.status == PurchaseStatus.canceled);
      if (p.productID != kPlayProductId && !unassigned) continue;
      _purchaseUpdates++;
      final status = _status(p);
      switch (status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          _hasPendingPurchase = false;
          final isRestore = p.status == PurchaseStatus.restored || restoring.value;
          if (isRestore) _restoreDelivered = true;
          final alreadyPro = _isPro?.call() ?? false;
          _onUnlocked?.call();
          unlocked.value++;
          if (!silent || !alreadyPro) {
            notice.value = isRestore ? _restored : _unlocked;
          }
        case PurchaseStatus.canceled:
          _handleCanceled(silent);
        case PurchaseStatus.pending:
          _hasPendingPurchase = true;
          if (restoring.value) _restoreSawPending = true;
          if (!silent) notice.value = _pending;
        case PurchaseStatus.error:
          _hasPendingPurchase = false;
          final code = p.error?.code.trim() ?? '';
          final message = (p.error?.message ?? '').trim();
          if (_isCancellation(code, message)) {
            _handleCanceled(silent);
          } else if (_isAlreadyOwned(code, message)) {
            if (!silent) unawaited(_restorePurchases());
          } else {
            if (restoring.value) _restoreFailed = true;
            if (!silent) notice.value = _purchaseFailed;
          }
      }

      if (generation != _generation) return;
      if (p.pendingCompletePurchase &&
          (status == PurchaseStatus.purchased || status == PurchaseStatus.restored)) {
        try {
          await backend.completePurchase(p);
        } catch (error) {
          debugPrint('completePurchase failed: $error');
        }
      }
    }
  }

  bool _isCancellation(String code, String message) =>
      _matchesError(code, message, const [
        'usercanceled',
        'usercancelled',
        'paymentcancelled',
        'purchasecancelled',
      ]);

  bool _isAlreadyOwned(String code, String message) =>
      code == '7' || _matchesError(code, message, const ['itemalreadyowned']);

  bool _matchesError(String code, String message, List<String> names) {
    final separators = RegExp(r'[^a-z0-9]');
    final normalizedCode = code.toLowerCase().replaceAll(separators, '');
    final normalizedMessage = message.toLowerCase().replaceAll(separators, '');
    return names.any((name) =>
        normalizedCode == name ||
        normalizedCode == 'billingresponse$name' ||
        normalizedMessage == name ||
        normalizedMessage.startsWith('billingresponse$name'));
  }

  void _handleCanceled(bool silent) {
    _hasPendingPurchase = false;
    if (restoring.value) _restoreFailed = true;
    if (!silent) notice.value = _canceled;
  }

  @override
  Future<void> buyPro() async {
    if (buying.value || restoring.value || _isPro?.call() == true) return;
    final generation = _generation;
    final displayedPrice = price.value;
    final displayedTrial = hasFreeTrial.value;
    buying.value = true;
    try {
      await _sync;
      if (generation != _generation || _isPro?.call() == true) return;
      final available = await _checkAvailable(generation);
      if (generation != _generation) return;
      if (!available) {
        notice.value = _unavailableMsg;
        return;
      }
      final product = await _queryProduct();
      if (generation != _generation) return;
      if (product == null) {
        notice.value = _productUnavailable;
        return;
      }
      _showPrice(product);
      // If Play changes the terms, show them and wait for a new tap.
      if (price.value != displayedPrice ||
          hasFreeTrial.value != displayedTrial) {
        return;
      }
      final updatesBeforeLaunch = _purchaseUpdates;
      final launched = await _backend.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      );
      if (!launched && generation == _generation &&
          _purchaseUpdates == updatesBeforeLaunch) {
        notice.value = _purchaseFailed;
      }
    } on PlatformException catch (error) {
      if (generation != _generation) return;
      final message = error.message ?? '';
      if (_isAlreadyOwned(error.code, message)) {
        unawaited(_restorePurchases());
      } else if (_isCancellation(error.code, message)) {
        _handleCanceled(false);
      } else {
        notice.value = _purchaseFailed;
      }
    } catch (error) {
      debugPrint('buyPro failed: $error');
      if (generation == _generation) notice.value = _purchaseFailed;
    } finally {
      if (generation == _generation) buying.value = false;
    }
  }

  @override
  Future<void> restore() async {
    if (buying.value) return;
    await _restorePurchases();
  }

  Future<void> _restorePurchases() async {
    if (restoring.value) return;
    final generation = _generation;
    final elapsed = Stopwatch()..start();
    final timeout = restoreTimeout;
    Duration remaining() => timeout - elapsed.elapsed;
    restoring.value = true;
    try {
      await _sync?.timeout(remaining());
      if (generation != _generation) return;
      final available = await _checkAvailable(generation).timeout(remaining());
      if (generation != _generation) return;
      if (!available) {
        notice.value = _unavailableMsg;
        return;
      }
      _beginInventory();
      notice.value = _looking;
      await _backend.restorePurchases().timeout(remaining());
      if (generation == _generation && _restoreFailed && notice.value == _looking) {
        notice.value = _restoreError;
      }
      if (generation == _generation && !_restoreDelivered &&
          !_restoreSawPending && !_restoreFailed) {
        final settle = restoreSettleDelay;
        if (settle > remaining()) {
          await Future<void>.delayed(remaining());
          throw TimeoutException('Settling purchase updates timed out', timeout);
        }
        await Future<void>.delayed(settle);
        if (generation == _generation && !_restoreDelivered &&
            !_restoreSawPending && !_restoreFailed) {
          _revokeIfExpired(generation);
          notice.value = _receivedBatch ? _noPrevious : _restoreError;
        }
      }
    } catch (error) {
      debugPrint('restore failed: $error');
      if (generation == _generation && !_restoreDelivered && !_restoreSawPending) {
        notice.value = _restoreError;
      }
    } finally {
      if (generation == _generation) restoring.value = false;
    }
  }

  String get _restored => tr(
    zh: '已恢复 Pro,欢迎回来!',
    en: 'Pro restored — welcome back!',
    zht: '已恢復 Pro，歡迎回來！',
    ja: 'Pro を復元しました。おかえりなさい！',
    ko: 'Pro를 복원했습니다. 다시 오신 것을 환영합니다!',
    de: 'Pro wiederhergestellt – willkommen zurück!',
    fr: 'Pro restauré, bon retour\u00A0!',
    es: '¡Pro restaurado! Bienvenido de nuevo.',
    pt: 'Pro restaurado. Que bom ter você de volta!',
    it: 'Pro ripristinato, bentornato!',
  );

  String get _unlocked => tr(
    zh: 'Pro 已解锁,感谢支持!',
    en: 'Pro unlocked — thank you!',
    zht: 'Pro 已解鎖，感謝支持！',
    ja: 'Pro のロックを解除しました。ありがとうございます！',
    ko: 'Pro가 잠금 해제되었습니다. 감사합니다!',
    de: 'Pro freigeschaltet – danke!',
    fr: 'Pro débloqué, merci\u00A0!',
    es: '¡Pro desbloqueado, gracias!',
    pt: 'Pro desbloqueado. Obrigado!',
    it: 'Pro sbloccato, grazie!',
  );

  String get _purchaseFailed => tr(
    zh: '购买失败,请稍后重试',
    en: 'Purchase failed, please try again',
    zht: '購買失敗，請稍後再試',
    ja: '購入できませんでした。もう一度お試しください',
    ko: '구매하지 못했습니다. 다시 시도하세요',
    de: 'Kauf fehlgeschlagen, bitte erneut versuchen',
    fr: 'Échec de l’achat, veuillez réessayer',
    es: 'No se pudo completar la compra; inténtalo de nuevo',
    pt: 'Falha na compra. Tente novamente',
    it: 'Acquisto non riuscito, riprova',
  );

  String get _pending => tr(
    zh: '等待支付确认…',
    en: 'Waiting for payment confirmation…',
    zht: '等待付款確認…',
    ja: '支払いの確認を待っています…',
    ko: '결제 확인을 기다리는 중…',
    de: 'Warte auf Zahlungsbestätigung …',
    fr: 'En attente de la confirmation du paiement…',
    es: 'Esperando la confirmación del pago…',
    pt: 'Aguardando a confirmação do pagamento…',
    it: 'In attesa della conferma del pagamento…',
  );

  String get _productUnavailable => tr(
    zh: '商品暂不可用,请稍后重试',
    en: 'Product not available yet, please try again later',
    zht: '商品暫時無法使用，請稍後再試',
    ja: 'この商品はまだ利用できません。しばらくしてからお試しください',
    ko: '아직 상품을 사용할 수 없습니다. 잠시 후 다시 시도하세요',
    de: 'Produkt noch nicht verfügbar, bitte später erneut versuchen',
    fr: 'Produit pas encore disponible, réessayez plus tard',
    es: 'El producto aún no está disponible; inténtalo más tarde',
    pt: 'Produto ainda indisponível. Tente novamente mais tarde',
    it: 'Prodotto non ancora disponibile, riprova più tardi',
  );

  String get _looking => tr(
    zh: '正在查找已购记录…',
    en: 'Looking for past purchases…',
    zht: '正在尋找購買記錄…',
    ja: '過去の購入を確認しています…',
    ko: '이전 구매 내역을 찾는 중…',
    de: 'Suche nach früheren Käufen …',
    fr: 'Recherche des achats précédents…',
    es: 'Buscando compras anteriores…',
    pt: 'Procurando compras anteriores…',
    it: 'Ricerca degli acquisti precedenti…',
  );

  String get _restoreError => tr(
    zh: '恢复购买失败',
    en: 'Could not restore purchases',
    zht: '無法恢復購買',
    ja: '購入を復元できませんでした',
    ko: '구매를 복원하지 못했습니다',
    de: 'Käufe konnten nicht wiederhergestellt werden',
    fr: 'Impossible de restaurer les achats',
    es: 'No se pudieron restaurar las compras',
    pt: 'Não foi possível restaurar as compras',
    it: 'Impossibile ripristinare gli acquisti',
  );

  String get _noPrevious => tr(
    zh: '这个商店账号下没有找到可恢复的购买',
    en: 'No previous purchase was found for this store account',
    zht: '這個商店帳號下找不到可恢復的購買',
    ja: 'このストアアカウントには復元できる購入がありません',
    ko: '이 스토어 계정에서 복원할 구매를 찾지 못했습니다',
    de: 'Für dieses Store-Konto wurde kein früherer Kauf gefunden',
    fr: 'Aucun achat précédent trouvé pour ce compte',
    es: 'No se encontró ninguna compra anterior en esta cuenta',
    pt: 'Nenhuma compra anterior encontrada nesta conta',
    it: 'Nessun acquisto precedente trovato per questo account',
  );

  String get _canceled => tr(
    zh: '购买已取消',
    en: 'Purchase canceled',
    zht: '購買已取消',
    ja: '購入がキャンセルされました',
    ko: '구매가 취소되었습니다',
    de: 'Kauf abgebrochen',
    fr: 'Achat annulé',
    es: 'Compra cancelada',
    pt: 'Compra cancelada',
    it: 'Acquisto annullato',
  );

  @override
  void dispose() {
    _generation++;
    _onRevoked = null;
    hasFreeTrial.value = false;
    unawaited(_sub?.cancel());
    if (_inited) WidgetsBinding.instance.removeObserver(this);
    _priceRetry?.cancel();
    _sub = null;
    _onUnlocked = null;
    _isPro = null;
    _inited = false;
    _available = false;
    _hasPendingPurchase = false;
    _restoreDelivered = false;
    _restoreSawPending = false;
    _restoreFailed = false;
    _sync = null;
    _priceLoading = false;
    _priceRetry = null;
    _lastPriceAttempt = null;
    _lastSync = null;
    _purchaseUpdates = 0;
    backendOverride = null;
    retryDelaysSeconds = _retryDelays;
    restoreSettleDelay = _settleDelay;
    restoreTimeout = _timeout;
    price.value = null;
    notice.value = null;
    buying.value = false;
    restoring.value = false;
    unlocked.value = 0;
  }
}
