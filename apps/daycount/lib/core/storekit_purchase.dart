part of 'purchase.dart';

/// Original StoreKit purchase flow, including its price retries and messages.
class _StoreKitPurchases extends PurchaseService {
  static const String kProProductId = 'com.noobclaw.daycount.pro_unlock';

  VoidCallback? _onUnlocked;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool _available = false;
  bool _inited = false;

  /// Set by the purchase stream whenever a restore delivers something, so
  /// [restore] can tell the user when it delivered nothing. Both stores
  /// stay silent in that case, and Apple's reviewers tap "Restore" on a
  /// fresh account expecting a response.
  bool _restoreDelivered = false;

  static bool get _isApple => Platform.isIOS || Platform.isMacOS;

  String get _unavailableMsg => _isApple
      ? tr(
          zh: '应用商店不可用(请确认已登录 App Store)',
          en: 'Store unavailable (make sure you are signed in to the App Store)',
          zht: 'App Store 無法使用（請確認已登入 App Store）',
          ja: 'ストアを利用できません（App Store にサインインしているか確認してください）',
          ko: '스토어를 사용할 수 없습니다(App Store에 로그인했는지 확인하세요)',
          de: 'Store nicht verfügbar (bitte im App Store anmelden)',
          fr: 'Boutique indisponible (vérifiez que vous êtes connecté à l’App Store)',
          es: 'Tienda no disponible (comprueba que has iniciado sesión en el App Store)',
          pt: 'Loja indisponível (verifique se você entrou na App Store)',
          it: 'Store non disponibile (verifica di aver effettuato l’accesso all’App Store)',
        )
      : tr(
          zh: '应用商店不可用(需要从 Google Play 安装并登录)',
          en: 'Store unavailable (install via Google Play and sign in)',
          zht: '商店無法使用（需從 Google Play 安裝並登入）',
          ja: 'ストアを利用できません（Google Play からインストールしてサインインしてください）',
          ko: '스토어를 사용할 수 없습니다(Google Play에서 설치하고 로그인하세요)',
          de: 'Store nicht verfügbar (über Google Play installieren und anmelden)',
          fr: 'Boutique indisponible (installez via Google Play et connectez-vous)',
          es: 'Tienda no disponible (instala desde Google Play e inicia sesión)',
          pt: 'Loja indisponível (instale pelo Google Play e entre na conta)',
          it: 'Store non disponibile (installa da Google Play ed effettua l’accesso)',
        );

  /// Call once at startup. [onUnlocked] flips the app's persisted Pro flag;
  /// it fires for both fresh purchases and restores.
  @override
  Future<void> init({
    required VoidCallback onUnlocked,
    VoidCallback? onRevoked,
    bool Function()? isPro,
  }) async {
    _onUnlocked = onUnlocked;
    if (_inited) return;
    _inited = true;
    try {
      _sub = _backend.purchaseStream.listen(
        _handlePurchases,
        onError: (Object e) => debugPrint('purchase stream error: $e'),
      );
      _available = await _backend.isAvailable();
      if (_available) await _loadPrice();
    } catch (e) {
      // No billing backend (emulator, tests, sideload) — stay silent.
      debugPrint('PurchaseService.init skipped: $e');
      _available = false;
    }
  }

  bool _priceLoading = false;
  DateTime? _lastPriceAttempt;

  /// Ask the store what it will actually charge, so the paywall can show that
  /// instead of a hardcoded figure. StoreKit is often not ready in the first
  /// seconds after launch and Play answers late on a cold start, so one
  /// failed lookup must not leave the price empty for the whole session:
  /// retry with a short backoff, and let the UI ask again via [ensurePrice].
  Future<void> _loadPrice() async {
    if (_priceLoading) return;
    _priceLoading = true;
    _lastPriceAttempt = DateTime.now();
    try {
      for (final delay in const [0, 2, 5, 10]) {
        if (delay > 0) await Future<void>.delayed(Duration(seconds: delay));
        try {
          final resp =
              await _backend.queryProductDetails({kProProductId});
          if (resp.productDetails.isNotEmpty) {
            price.value = resp.productDetails.first.price;
            return;
          }
          debugPrint('price lookup: product not found (${resp.notFoundIDs})');
        } catch (e) {
          debugPrint('price lookup failed: $e');
        }
      }
    } finally {
      _priceLoading = false;
    }
  }

  /// Called by every widget that displays the price. A no-op once the store
  /// has answered; otherwise re-checks store availability and looks the price
  /// up again (at most once per 20 s), so opening Settings or the Pro sheet
  /// after the network came up shows the real figure instead of the fallback.
  @override
  Future<void> ensurePrice() async {
    if (price.value != null || _priceLoading) return;
    final last = _lastPriceAttempt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 20)) {
      return;
    }
    try {
      if (!_available) _available = await _backend.isAvailable();
      if (_available) await _loadPrice();
    } catch (e) {
      debugPrint('ensurePrice failed: $e');
    }
  }

  Future<void> _handlePurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      if (p.status == PurchaseStatus.purchased ||
          p.status == PurchaseStatus.restored) {
        if (p.status == PurchaseStatus.restored) _restoreDelivered = true;
        if (p.productID == kProProductId) {
          _onUnlocked?.call();
          unlocked.value++;
          notice.value = p.status == PurchaseStatus.restored
              ? tr(zh: '已恢复 Pro,欢迎回来!', en: 'Pro restored — welcome back!', zht: '已恢復 Pro，歡迎回來！', ja: 'Pro を復元しました。おかえりなさい！', ko: 'Pro를 복원했습니다. 다시 오신 걸 환영해요!', de: 'Pro wiederhergestellt – willkommen zurück!', fr: 'Pro restauré — bon retour !', es: 'Pro restaurado: ¡bienvenido de nuevo!', pt: 'Pro restaurado — que bom ter você de volta!', it: 'Pro ripristinato: bentornato!')
              : tr(zh: 'Pro 已解锁,感谢支持!', en: 'Pro unlocked — thank you!', zht: 'Pro 已解鎖，感謝支持！', ja: 'Pro を解除しました。ありがとうございます！', ko: 'Pro가 잠금 해제되었습니다. 감사합니다!', de: 'Pro freigeschaltet – danke!', fr: 'Pro débloqué — merci !', es: 'Pro desbloqueado: ¡gracias!', pt: 'Pro desbloqueado — obrigado!', it: 'Pro sbloccato: grazie!');
        }
      } else if (p.status == PurchaseStatus.error) {
        notice.value = p.error?.message ??
            tr(zh: '购买失败,请稍后重试', en: 'Purchase failed, please try again', zht: '購買失敗，請稍後再試', ja: '購入できませんでした。もう一度お試しください', ko: '구매하지 못했습니다. 다시 시도해 주세요', de: 'Kauf fehlgeschlagen, bitte erneut versuchen', fr: 'Échec de l’achat, veuillez réessayer', es: 'No se pudo completar la compra; inténtalo de nuevo', pt: 'Falha na compra, tente novamente', it: 'Acquisto non riuscito, riprova');
      } else if (p.status == PurchaseStatus.pending) {
        notice.value =
            tr(zh: '等待支付确认…', en: 'Waiting for payment confirmation…', zht: '等待付款確認…', ja: '支払いの確認を待っています…', ko: '결제 확인을 기다리는 중…', de: 'Warte auf Zahlungsbestätigung …', fr: 'En attente de la confirmation du paiement…', es: 'Esperando la confirmación del pago…', pt: 'Aguardando a confirmação do pagamento…', it: 'In attesa della conferma del pagamento…');
      }
      if (p.pendingCompletePurchase) {
        try {
          await _backend.completePurchase(p);
        } catch (e) {
          debugPrint('completePurchase failed: $e');
        }
      }
    }
  }

  /// Launch the store's purchase sheet for the Pro unlock.
  @override
  Future<void> buyPro() async {
    if (!_available) {
      notice.value = _unavailableMsg;
      return;
    }
    try {
      final resp =
          await _backend.queryProductDetails({kProProductId});
      if (resp.productDetails.isEmpty) {
        notice.value = tr(
          zh: '商品暂不可用,请稍后重试',
          en: 'Product not available yet, please try again later',
          zht: '商品暫時無法購買，請稍後再試',
          ja: 'この商品はまだ購入できません。しばらくしてからお試しください',
          ko: '상품을 아직 구매할 수 없습니다. 잠시 후 다시 시도해 주세요',
          de: 'Produkt noch nicht verfügbar, bitte später erneut versuchen',
          fr: 'Produit pas encore disponible, réessayez plus tard',
          es: 'El producto aún no está disponible; inténtalo más tarde',
          pt: 'Produto ainda indisponível, tente mais tarde',
          it: 'Prodotto non ancora disponibile, riprova più tardi',
        );
        return;
      }
      await _backend.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: resp.productDetails.first),
      );
    } catch (e) {
      debugPrint('buyPro failed: $e');
      notice.value =
          tr(zh: '购买失败,请稍后重试', en: 'Purchase failed, please try again', zht: '購買失敗，請稍後再試', ja: '購入できませんでした。もう一度お試しください', ko: '구매하지 못했습니다. 다시 시도해 주세요', de: 'Kauf fehlgeschlagen, bitte erneut versuchen', fr: 'Échec de l’achat, veuillez réessayer', es: 'No se pudo completar la compra; inténtalo de nuevo', pt: 'Falha na compra, tente novamente', it: 'Acquisto non riuscito, riprova');
    }
  }

  /// Re-deliver past purchases (new device, reinstall). Results arrive on the
  /// purchase stream as [PurchaseStatus.restored]; if nothing has arrived a
  /// few seconds later, say so — silence reads as a broken button.
  @override
  Future<void> restore() async {
    if (!_available) {
      notice.value = _unavailableMsg;
      return;
    }
    _restoreDelivered = false;
    notice.value = tr(zh: '正在查找已购记录…', en: 'Looking for past purchases…', zht: '正在尋找先前的購買…', ja: '過去の購入を確認しています…', ko: '이전 구매 내역을 찾는 중…', de: 'Suche nach früheren Käufen …', fr: 'Recherche des achats précédents…', es: 'Buscando compras anteriores…', pt: 'Procurando compras anteriores…', it: 'Ricerca degli acquisti precedenti…');
    try {
      await _backend.restorePurchases();
    } catch (e) {
      debugPrint('restore failed: $e');
      notice.value = tr(zh: '恢复购买失败', en: 'Could not restore purchases', zht: '無法恢復購買', ja: '購入を復元できませんでした', ko: '구매를 복원하지 못했습니다', de: 'Käufe konnten nicht wiederhergestellt werden', fr: 'Impossible de restaurer les achats', es: 'No se pudieron restaurar las compras', pt: 'Não foi possível restaurar as compras', it: 'Impossibile ripristinare gli acquisti');
      return;
    }
    await Future<void>.delayed(const Duration(seconds: 5));
    if (!_restoreDelivered) {
      notice.value = tr(
        zh: '这个商店账号下没有找到可恢复的购买',
        en: 'No previous purchase was found for this store account',
        zht: '這個商店帳號下沒有找到可恢復的購買',
        ja: 'このストアアカウントには復元できる購入がありません',
        ko: '이 스토어 계정에서 복원할 구매를 찾지 못했습니다',
        de: 'Für dieses Store-Konto wurde kein früherer Kauf gefunden',
        fr: 'Aucun achat précédent trouvé pour ce compte',
        es: 'No se encontró ninguna compra anterior en esta cuenta',
        pt: 'Nenhuma compra anterior encontrada nesta conta',
        it: 'Nessun acquisto precedente trovato per questo account',
      );
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _sub = null;
    _inited = false;
  }
}
