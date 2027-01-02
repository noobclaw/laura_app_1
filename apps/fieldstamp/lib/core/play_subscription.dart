import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'l10n.dart';

const playFallback = r'$9.99';

String get annualTitle => tr(
      en: 'Annual Subscription',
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
      en: 'Renews automatically every year. Cancel anytime in Google Play before the next charge.',
      zh: '每年自动续订。可随时在下次扣款前通过 Google Play 取消。',
      zht: '每年自動續訂。可隨時在下次扣款前透過 Google Play 取消。',
      ja: '毎年自動更新されます。次回の請求前に Google Play でいつでも解約できます。',
      ko: '매년 자동 갱신됩니다. 다음 결제 전에 Google Play에서 언제든지 취소할 수 있습니다.',
      de: 'Verlängert sich automatisch jedes Jahr. Vor der nächsten Abbuchung jederzeit bei Google Play kündbar.',
      fr: 'Renouvellement automatique chaque année. Résiliez à tout moment dans Google Play avant le prochain paiement.',
      es: 'Se renueva automáticamente cada año. Cancela cuando quieras en Google Play antes del próximo cobro.',
      pt: 'Renovação automática anual. Cancele quando quiser no Google Play antes da próxima cobrança.',
      it: 'Rinnovo automatico annuale. Puoi annullare in qualsiasi momento su Google Play prima del prossimo addebito.',
    );

bool get isPlayStore => defaultTargetPlatform == TargetPlatform.android;

const _package = 'com.coinnaut.fieldstamp';
final manageUrl = Uri.https('play.google.com', '/store/account/subscriptions', {
  'sku': '$_package.pro_yearly',
  'package': _package,
});

String get manageLabel => tr(
      en: 'Manage subscription',
      zh: '管理订阅',
      zht: '管理訂閱',
      ja: '定期購入の管理',
      ko: '구독 관리',
      de: 'Abo verwalten',
      fr: 'Gérer l’abonnement',
      es: 'Gestionar suscripción',
      pt: 'Gerenciar assinatura',
      it: 'Gestisci abbonamento',
    );

Future<void> manageSubscription(BuildContext context) async {
  try {
    if (await launchUrl(manageUrl, mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // A device without a browser or Play can still display the destination.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: SelectableText('$manageLabel\n$manageUrl')),
    );
  }
}

String get playTerms =>
    '$annualTitle · Google Play\n$renewalTerms\n\n'
    'https://play.google.com/intl/en_us/about/play-terms/';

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
