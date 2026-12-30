import 'package:flutter/material.dart';

import 'l10n.dart';

const playFallback = r'$12.99';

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
      en: 'Auto-renews yearly unless canceled at least 24 hours before renewal. Cancel anytime in Google Play → Subscriptions.',
      zh: '每年自动续订，除非在续订前至少 24 小时取消。可随时在 Google Play → 订阅中取消。',
      zht: '每年自動續訂，除非在續訂前至少 24 小時取消。可隨時在 Google Play → 訂閱中取消。',
      ja: '更新の 24 時間前までに解約しない限り、毎年自動更新されます。Google Play → 定期購入からいつでも解約できます。',
      ko: '갱신 최소 24시간 전까지 취소하지 않으면 매년 자동 갱신됩니다. Google Play → 정기 결제에서 언제든지 취소할 수 있습니다.',
      de: 'Automatische jährliche Verlängerung, sofern du nicht mindestens 24 Stunden vorher kündigst. Jederzeit unter Google Play → Abos kündbar.',
      fr: 'Renouvellement annuel automatique sauf résiliation au moins 24 h avant l’échéance. Résiliez à tout moment dans Google Play → Abonnements.',
      es: 'Se renueva cada año salvo que canceles al menos 24 horas antes de la renovación. Cancela en cualquier momento en Google Play → Suscripciones.',
      pt: 'Renovação anual automática, a menos que você cancele com pelo menos 24 horas de antecedência. Cancele quando quiser em Google Play → Assinaturas.',
      it: 'Si rinnova automaticamente ogni anno salvo disdetta almeno 24 ore prima del rinnovo. Puoi annullare quando vuoi in Google Play → Abbonamenti.',
    );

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
              Text(annualTitle, style: TextStyle(color: ink, fontSize: 16)),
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
