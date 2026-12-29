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
        Button(k.t("restore")) { Task { await store.restorePurchases() } }
        Button(k.t("manage")) { Task { await store.showManageSubscriptions() } }
        if store.failed { Text(k.t("failed")).foregroundStyle(Ceramic.honey) }
    }
}
struct PaywallView: View {
    @EnvironmentObject var k: Kitchen
    @EnvironmentObject var store: SubscriptionStore
    @State private var selection = Tier.annual
    var body: some View {
        ScrollView {
            VStack(spacing:13) {
                Image("panlio_brand").resizable().frame(width:90,height:90).clipShape(RoundedRectangle(cornerRadius:24))
                Text("Panlio Pro").font(.system(size:32,weight:.bold,design:.serif))
                if let trigger = k.wall, trigger != "settings" { Text(k.t(trigger)).font(.headline) }
                Text(k.t("pitch")).multilineTextAlignment(.center)
                ForEach(Tier.allCases,id:\.self) { tier in
                    let price = store.prices[tier]?.displayPrice ?? "…"
                    Button { selection = tier } label: {
                        VStack(alignment:.leading,spacing:5) {
                            HStack {
                                Image(systemName:selection == tier ? "checkmark.circle.fill" : "circle").foregroundStyle(Ceramic.terra)
                                Text(k.t(tier.rawValue)).bold()
                                Spacer()
                                Text(price).font(tier == .annual ? .title2.bold() : .headline)
                            }
                            if tier == .annual && store.eligible { Text(k.t("trial")+" "+price+" · "+k.t("annual")).foregroundStyle(Ceramic.sage) }
                        }.ceramic(tier == selection)
                    }.buttonStyle(.plain)
                }
                if store.pro { Text(k.t("active")).font(.callout) }
                Button { Task { await store.buy(selection) } } label: {
                    let price = store.prices[selection]?.displayPrice ?? "…"
                    Text(k.t(selection.cta(store.eligible))+" · "+price+" · "+k.t(selection.rawValue)).primaryAction()
                }.disabled(store.loading || store.pro || store.prices[selection] == nil)
                Button(k.t("free_plan")) { k.wall = nil }
                Text(k.t("legal")).font(.footnote)
                StoreControls()
                LegalLinks()
            }.padding(20)
        }.background(Ceramic.linen).foregroundStyle(Ceramic.ink).tint(Ceramic.terra)
            .task { await store.start() }
    }
}
