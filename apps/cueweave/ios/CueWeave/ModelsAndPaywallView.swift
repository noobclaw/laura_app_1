import SwiftUI
import Speech
import StoreKit

struct ProCard: View {
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var store: StoreManager
    @State private var selectedPlan: SubscriptionPlan = .yearly

    private var choice: SubscriptionPlan {
        store.products[selectedPlan] != nil ? selectedPlan : (store.products[.yearly] != nil ? .yearly : .monthly)
    }

    private func planCard(_ plan: SubscriptionPlan) -> some View {
        let yearly = plan == .yearly
        let selected = choice == plan
        let product = store.products[plan]
        return Button { selectedPlan = plan } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(selected ? .cinema : .muted)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(studio.t(yearly ? "yearly" : "monthly")).font(.deck(16, true))
                        if yearly && product != nil {
                            Text(studio.t("best_value")).font(.deck(12, true)).foregroundColor(.obsidian)
                                .padding(.horizontal, 9).padding(.vertical, 4).background(Color.amber, in: Capsule())
                        }
                    }
                    if let product {
                        Text(product.displayPrice + studio.t(yearly ? "per_year" : "per_month"))
                            .font(.deck(21, true))
                        if yearly && store.eligibleForTrial {
                            Text(String(format: studio.t("trial_then"), product.displayPrice))
                                .font(.deck(14)).foregroundColor(.amber)
                        }
                    } else {
                        Text(studio.t("unavailable")).foregroundColor(.muted)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(14).panel(selected ? Color(rgb:0x281C1E) : .deck, border: selected ? .cinema : .edge)
        }.buttonStyle(.plain).multilineTextAlignment(.leading)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .disabled(product == nil || store.purchasing || store.restoring)
    }

    @ViewBuilder private var subscriptionOptions: some View {
        if let plan = store.activePlan {
            Label(studio.t("unlocked") + " · " + studio.t(plan == .yearly ? "yearly" : "monthly"),
                  systemImage: "checkmark.seal.fill").foregroundColor(.amber)
            Button { Task { await store.manageSubscriptions() } } label: {
                Text(studio.t("manage_subscription")).cta()
            }.buttonStyle(.plain)
        } else if store.loadingProducts && store.products.isEmpty {
            ProgressView().tint(.cinema).frame(maxWidth: .infinity)
        } else if store.products.isEmpty {
            Text(studio.t("store_error"))
            Button(studio.t("retry")) { Task { await store.loadProducts() } }
                .buttonStyle(.borderedProminent).tint(.cinema)
        } else {
            ForEach(SubscriptionPlan.allCases, id: \.self) { plan in planCard(plan) }
            Button {
                let plan = choice
                Task { await store.buy(plan) }
            } label: {
                if store.purchasing {
                    ProgressView().tint(.white).cta()
                } else {
                    Text(studio.t(choice == .yearly && store.eligibleForTrial ? "start_trial" : "subscribe")).cta()
                }
            }.buttonStyle(.plain).disabled(store.purchasing || store.restoring || store.loadingProducts)
            if store.products.count < 2 {
                Button(studio.t("retry")) { Task { await store.loadProducts() } }.disabled(store.loadingProducts)
            }
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Image("cueweave_brand").resizable().frame(width:30,height:30).cornerRadius(7)
                Text(studio.t("pro")).font(.deck(26,true))
            }
            ForEach(["unlimited","watermark","pro_export"],id:\.self) { key in
                HStack {
                    Image(systemName:"checkmark").foregroundColor(.cinema)
                    Text(studio.t(key))
                }
            }
            Divider()
            Text(studio.t("free_limit")).font(.deck(13)).foregroundColor(.muted)
            subscriptionOptions
        }.padding(20).background(alignment:.topTrailing) {
            Canvas { context,size in
                for i in 0...36 {
                    var path = Path()
                    let d = CGFloat(i)*2
                    path.move(to:CGPoint(x:size.width*0.38,y:150+d))
                    path.addCurve(to:CGPoint(x:size.width+20,y:d-20),
                                  control1:CGPoint(x:size.width*0.68,y:d-68),
                                  control2:CGPoint(x:size.width*0.66,y:142+d))
                    context.stroke(path,with:.color(.cinema.opacity(0.32)),lineWidth:0.8)
                }
            }.clipped().cornerRadius(18)
        }.panel(Color(rgb:0x231C22),border:.cinema.opacity(0.5))
    }
}
struct ModelsAndPaywallView: View {
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var store: StoreManager
    @EnvironmentObject var models: ModelManager
    private var available: Bool {
        SFSpeechRecognizer(locale:Locale(identifier:studio.language))?.supportsOnDeviceRecognition == true
    }
    private func model(_ variant: WhisperVariant?) -> some View {
        let id = variant?.id ?? "instant"
        let selected = studio.engine == id
        let installed = variant?.cached != nil
        return HStack(spacing:14) {
            Image(systemName:variant == nil ? "waveform" : "cpu").font(.title2).foregroundColor(selected ? .cinema : .titanium)
            VStack(alignment:.leading,spacing:7) {
                Text(variant?.label ?? studio.t("instant")).font(.deck(16,true))
                if let variant {
                    Text(variant.bytesLabel+" · "+studio.t("langs")+(installed ? " · "+studio.t("offline") : ""))
                        .font(.deck(12)).foregroundColor(.muted)
                    if models.downloading == variant { ProgressView(value:models.progress) }
                } else {
                    Text(studio.t(available ? "ready" : "unavailable")+" · 0 MB").font(.deck(12)).foregroundColor(.amber)
                }
            }
            Spacer()
            if selected { Image(systemName:"checkmark.circle.fill").foregroundColor(.cinema) }
            if let variant {
                Button {
                    if installed {
                        if selected { studio.engine = "instant" }
                        models.delete(variant)
                    } else if models.downloading == variant { models.cancel() }
                    else { models.download(variant) }
                } label: {
                    Image(systemName:installed ? "trash" : models.downloading == variant ? "xmark" : "arrow.down.to.line")
                        .padding(6)
                }
            }
        }.padding(16).frame(minHeight:78)
        .panel(selected ? Color(rgb:0x281C1E) : .deck,border:selected ? .cinema : .edge)
        .contentShape(Rectangle()).onTapGesture {
            if variant == nil || installed { studio.engine = id }
            else if let variant { models.download(variant) }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                Text(studio.t("speech")).font(.deck(20,true))
                model(nil)
                ForEach(WhisperVariant.allCases) { variant in model(variant) }
                Label(studio.t("private_video"),systemImage:"lock").font(.deck(13)).foregroundColor(.muted)
                ProCard().padding(.top,6)
                Text(studio.t("auto_renew_terms")).font(.deck(13)).foregroundColor(.muted)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    Button(studio.t("restore")) { Task { await store.restore() } }
                        .disabled(store.purchasing || store.restoring)
                        .frame(minHeight: 44)
                    if !store.pro {
                        Button(studio.t("manage_subscription")) { Task { await store.manageSubscriptions() } }
                            .frame(minHeight: 44)
                    }
                    HStack(spacing: 20) {
                        Link(studio.t("privacy"), destination: privacyURL)
                        Link(studio.t("terms"), destination: termsURL)
                    }.frame(minHeight: 44)
                }.font(.deck(14)).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }.padding(20)
        }.background(Color.obsidian.ignoresSafeArea()).navigationTitle(studio.t("models")).navigationBarTitleDisplayMode(.inline)
            .task { if store.products.count < 2 { await store.loadProducts() } }
    }
}
