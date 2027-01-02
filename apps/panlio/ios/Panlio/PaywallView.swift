import SwiftUI
import StoreKit

struct LegalLinks: View {
    @EnvironmentObject var k: Kitchen
    var body: some View {
        HStack { Link(k.t("privacy"),destination:privacyURL); Spacer(); Link(k.t("terms"),destination:termsURL) }
            .font(.footnote.bold())
    }
}
struct StoreControls: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    var body: some View {
        if store.restoring { ProgressView(k.t("restore")) }
        else if let key = store.restoreResult { Text(k.t(key)).badge() }
        Button(k.t("restore")) { Task { await store.restorePurchases() } }
            .disabled(store.restoring || store.loading)
        Button(k.t("manage")) { Task { await store.showManageSubscriptions() } }
        if store.failed { Text(k.t("failed")).foregroundStyle(Ceramic.honey) }
    }
}

struct PaywallView: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    var body: some View {
        ScrollView {
            VStack(spacing:12) {
                Image("panlio_brand").resizable().frame(width:88,height:88)
                    .clipShape(RoundedRectangle(cornerRadius:24))
                    .shadow(color:.black.opacity(0.15),radius:9,y:5)
                (Text("Panlio ")+Text("Pro").foregroundColor(Ceramic.terra))
                    .font(.system(size:36,weight:.bold,design:.serif))
                VStack(alignment:.leading,spacing:4) {
                    ForEach(["templates","auto_stock","unlimited"],id:\.self) { key in
                        Label(k.t(key),systemImage:"checkmark.circle.fill").font(.subheadline)
                    }
                }
                offers
                if !store.pro { Button(k.t("free_plan")) { k.wall = nil } }
                Text(k.t("legal")).font(.footnote).multilineTextAlignment(.center)
                StoreControls()
                LegalLinks()
            }.padding(20)
        }.background(Ceramic.linen.ignoresSafeArea())
            .foregroundStyle(Ceramic.ink).tint(Ceramic.accent)
            .overlay(alignment:.topTrailing) {
                Button { k.wall = nil } label: { RoundIcon(symbol:"xmark") }
                    .accessibilityLabel(k.t("cancel")).padding(12)
            }
    }

    @ViewBuilder var offers: some View {
        if let active = store.active {
            Text("Panlio Pro · "+k.t(active.rawValue)).badge()
            Text(k.t("active")).multilineTextAlignment(.center)
        } else if store.fetching {
            ProgressView()
        } else if store.prices.count == Tier.allCases.count, let price = store.prices[.annual]?.displayPrice {
            annualPlan(price:price)
            Button { Task { await store.buy(.annual) } } label: {
                if store.loading { ProgressView() }
                else { Text(k.t(Tier.annual.cta(store.eligible))).primaryAction() }
            }.disabled(store.loading || store.restoring)
        } else {
            Text(k.t("store_error")).multilineTextAlignment(.center)
            Button(k.t("retry")) { Task { await store.start() } }
        }
    }

    private func annualPlan(price: String) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(k.t(Tier.annual.rawValue)).font(Ceramic.bold)
                Spacer()
                VStack(alignment:.trailing) {
                    Text(price).font(.title2.bold())
                    Text(k.t("per_year")).font(.caption)
                }
            }
            if store.eligible {
                Text(String(format:k.t("trial"),price)).font(.subheadline).foregroundStyle(Ceramic.accent)
            }
        }.ceramic(true)
            .shadow(color:.black.opacity(0.08),radius:6,y:3)
    }
}
