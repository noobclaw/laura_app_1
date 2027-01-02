import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'l10n.dart';

bool get usesGooglePlay => defaultTargetPlatform == TargetPlatform.android;

const manageUrl = 'https://play.google.com/store/account/subscriptions?sku=com.coinnaut.goldenscout.pro_yearly&package=com.coinnaut.goldenscout';
const playFallback = r'$9.99';

String get annualTitle => tr(
      en: 'Yearly Subscription',
      zh: '年度订阅',
      zht: '年度訂閱',
      ja: '年間サブスクリプション',
      ko: '연간 구독',
      de: 'Jahresabo',
      fr: 'Abonnement annuel',
      es: 'Suscripción anual',
      pt: 'Assinatura anual',
      it: 'Abbonamento annuale',
    );

String get subscribeLabel => tr(
      en: 'Subscribe',
      zh: '订阅',
      zht: '訂閱',
      ja: '登録する',
      ko: '구독하기',
      de: 'Abonnieren',
      fr: 'S’abonner',
      es: 'Suscribirse',
      pt: 'Assinar',
      it: 'Abbonati',
    );

String get renewalTerms => tr(
      en: 'Renews automatically every year. Cancel anytime in Google Play before the trial or current year ends to avoid the next charge.',
      zh: '每年自动续订，可随时在 Google Play 取消。请在试用期或当前订阅期结束前取消，以避免下次扣费。',
      zht: '每年自動續訂，可隨時在 Google Play 取消。請在試用期或目前訂閱期結束前取消，以避免下次扣款。',
      ja: '毎年自動更新されます。Google Play でいつでも解約できます。次回の請求を避けるには、無料体験または現在の契約期間が終了する前に解約してください。',
      ko: '매년 자동 갱신됩니다. Google Play에서 언제든지 취소할 수 있습니다. 다음 결제를 피하려면 체험 또는 현재 구독 기간이 끝나기 전에 취소하세요.',
      de: 'Verlängert sich automatisch jedes Jahr. Du kannst jederzeit bei Google Play kündigen. Kündige vor Ablauf der Testphase oder des aktuellen Abojahres, um die nächste Zahlung zu vermeiden.',
      fr: 'Renouvellement automatique chaque année. Résiliez à tout moment dans Google Play, avant la fin de l’essai ou de l’année en cours pour éviter le prochain paiement.',
      es: 'Se renueva automáticamente cada año. Puedes cancelar en cualquier momento en Google Play. Cancela antes de que termine la prueba o el año en curso para evitar el próximo cobro.',
      pt: 'Renovação automática anual. Cancele quando quiser no Google Play, antes do fim do teste ou do ano vigente para evitar a próxima cobrança.',
      it: 'Si rinnova automaticamente ogni anno. Puoi annullare in qualsiasi momento su Google Play. Annulla prima della fine della prova o dell’anno in corso per evitare il prossimo addebito.',
    );

String get manageLabel => tr(
      en: 'Manage subscription', zh: '管理订阅', zht: '管理訂閱',
      ja: '定期購入を管理', ko: '구독 관리', de: 'Abo verwalten',
      fr: 'Gérer l’abonnement', es: 'Gestionar suscripción',
      pt: 'Gerenciar assinatura', it: 'Gestisci abbonamento',
    );

class ManageSubscription extends StatelessWidget {
  const ManageSubscription({super.key});

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(Uri.parse(manageUrl), mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (error) {
      debugPrint('Google Play unavailable: $error');
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(manageLabel),
        content: const SelectableText(manageUrl),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () => _open(context),
        child: Text(manageLabel),
      );
}

String annualPrice(String? amount) {
  final year = tr(
      en: 'year',
      zh: '年',
      zht: '年',
      ja: '年',
      ko: '년',
      de: 'Jahr',
      fr: 'an',
      es: 'año',
      pt: 'ano',
      it: 'anno',
    );
  return '${amount ?? playFallback} / $year';
}

String _trialPrice(String price) => tr(
      en: '7-day free trial, then $price',
      zh: '免费试用 7 天，之后按 $price 自动续订',
      zht: '免費試用 7 天，之後按 $price 自動續訂',
      ja: '7 日間無料、その後は $price',
      ko: '7일 무료 체험 후 $price',
      de: '7 Tage kostenlos, danach $price',
      fr: '7 jours gratuits, puis $price',
      es: '7 días gratis, después $price',
      pt: '7 dias grátis, depois $price',
      it: '7 giorni gratis, poi $price',
    );

class PlaySubscription extends StatelessWidget {
  const PlaySubscription({
    super.key,
    required this.price,
    required this.trial,
    required this.ink,
    required this.muted,
  });

  final ValueNotifier<String?> price;
  final ValueNotifier<bool> trial;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([price, trial]),
        builder: (context, _) {
          final amount = annualPrice(price.value);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Google Play · $annualTitle', style: TextStyle(color: ink, fontSize: 16)),
              const SizedBox(height: 4),
              Text(
                trial.value ? _trialPrice(amount) : amount,
                style: TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(renewalTerms, style: TextStyle(color: muted, fontSize: 14, height: 1.4)),
            ],
          );
        },
      );
}
