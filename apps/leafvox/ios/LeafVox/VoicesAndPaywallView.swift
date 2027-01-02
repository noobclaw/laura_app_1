import SwiftUI
import StoreKit

let privacyURL = URL(string:"https://256btc.com/privacy/")!
let termsURL = URL(string:"https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

struct StoreAlert: ViewModifier {
    @EnvironmentObject var lib: LibraryStore
    @EnvironmentObject var store: StoreManager

    func body(content: Content) -> some View {
        let message = store.failed ? "error_message" : store.statusKey
        return content.alert(lib.t(message ?? "error_message"), isPresented: Binding(
            get: { store.failed || store.statusKey != nil },
            set: { if !$0 { store.failed = false; store.statusKey = nil } }
        )) { Button(lib.t("done"), role: .cancel) {} }
    }
}

struct VoicesAndPaywallView: View {
    @EnvironmentObject var lib: LibraryStore
    @EnvironmentObject var player: SystemSpeechEngine
    @EnvironmentObject var studio: KokoroStudioEngine
    @EnvironmentObject var store: StoreManager
    @Environment(\.dismiss) var dismiss
    @State private var selectedPlan: SubscriptionPlan = .yearly
    var eligible: Bool { player.doc.lockedLanguage.hasPrefix("en") && (store.pro || player.doc.canPreview) }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text(lib.t("voices")).font(.editorial(34))
                Text(lib.t("airplane")).foregroundStyle(.secondary)
                VStack(spacing:14) {
                    Button { player.edit { $0.studio = false } } label: {
                        choice("speaker.wave.2",lib.t("system_voice"),lib.t("included"),!player.doc.studio)
                    }
                    Divider()
                    HStack {
                        Button {
                            if studio.ready { player.edit { $0.studio = true } }
                            else { studio.download() }
                        } label: {
                            choice("waveform","Kokoro-82M Studio Neural","≈98 MB · "+lib.t(studio.ready ? "offline":"english_only"),player.doc.studio && studio.ready)
                        }.disabled(!eligible || studio.loading)
                        if studio.loading {
                            ProgressView()
                            Button(lib.t("cancel")) { studio.cancel() }
                        } else if studio.ready {
                            Button {
                                player.pause(); player.doc.studio = false; lib.save()
                                Task { await studio.clear() }
                            } label: { Image(systemName:"trash") }.accessibilityLabel(lib.t("remove_pack"))
                        } else {
                            Button { studio.download() } label: { Image(systemName:"icloud.and.arrow.down") }
                                .disabled(!eligible).accessibilityLabel(lib.t("download"))
                        }
                    }
                    Picker(lib.t("speech"),selection:Binding(get:{player.doc.lockedLanguage},set:{ tag in
                        player.edit { $0.lockedLanguage = tag; $0.studio = false }
                    })) {
                        ForEach(speechTags,id:\.self) { Text(languageName($0)).tag($0) }
                    }.pickerStyle(.menu)
                }.panel()
                if studio.failed { Text(lib.t("error_message")).foregroundStyle(.red) }
                proCard
                Text(lib.t("auto_renew_terms")).font(.inter(14)).fixedSize(horizontal:false,vertical:true)
                VStack(spacing:4) {
                    Button(lib.t("restore")) { Task { await store.restore() } }
                        .disabled(store.restoring)
                    if !store.pro {
                        Button(lib.t("manage_subscription")) { Task { await store.manageSubscriptions() } }
                    }
                    Link(lib.t("privacy"),destination:privacyURL)
                    Link(lib.t("terms"),destination:termsURL)
                }.font(.inter(15,true)).buttonStyle(.borderless).controlSize(.large)
                    .frame(maxWidth:.infinity)
            }.padding(18)
        }.background(Color.paper).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(lib.t("done")) { dismiss() } }
            .task { if store.products.count < 2 { await store.loadProducts() } }
            .onChange(of: Set(store.products.keys), initial: true) { _, plans in
                if !plans.contains(selectedPlan), let onlyPlan = plans.first { selectedPlan = onlyPlan }
            }
            .modifier(StoreAlert())
    }

    private var proCard: some View {
        VStack(alignment:.leading,spacing:15) {
            Label("LeafVox",systemImage:"leaf.fill").font(.editorial(18)).foregroundStyle(.orange)
            Text(lib.t(store.pro ? "active_pro":"pro")).font(.editorial(29))
            Divider().overlay(.white.opacity(0.3))
            ForEach([lib.t("unlimited"),"Kokoro Studio",lib.t("layout")+" · "+lib.t("clean")],id:\.self) {
                Label($0,systemImage:"checkmark").tint(.orange)
            }
            if let plan = store.activePlan {
                Text(lib.t(plan == .yearly ? "yearly" : "monthly")).font(.inter(18,true))
                Button(lib.t("manage_subscription")) { Task { await store.manageSubscriptions() } }
                    .buttonStyle(.borderedProminent).tint(Color(hex:0xF7F4EC)).foregroundStyle(Color(hex:0x14453D))
            } else if store.loadingProducts && store.products.isEmpty {
                ProgressView().tint(.white).frame(maxWidth:.infinity)
            } else if store.products.isEmpty {
                Text(lib.t("not_available"))
                retryButton
            } else {
                ForEach(SubscriptionPlan.allCases, id: \.self) { plan in
                    if let product = store.products[plan] { planCard(plan, product) }
                }
                Button { Task { await store.buy(selectedPlan) } } label: {
                    Group {
                        if store.purchasing { ProgressView().tint(Color(hex:0x14453D)) }
                        else if selectedPlan == .yearly && store.eligibleForTrial { Text(lib.t("start_trial")) }
                        else { Text(lib.t("subscribe")) }
                    }.font(.inter(16,true)).frame(maxWidth:.infinity).padding()
                        .foregroundStyle(Color(hex:0x14453D)).background(Color(hex:0xF7F4EC),in:Capsule())
                }.disabled(store.purchasing || store.products[selectedPlan] == nil)
                Text(lib.t("preview")).font(.inter(13))
                if store.products.count < 2 { retryButton }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(22).foregroundStyle(.white)
            .background(alignment:.topTrailing) { Etching().frame(width:133,height:180).opacity(0.65) }
            .background(Color.forest,in:RoundedRectangle(cornerRadius:24))
    }

    private var retryButton: some View {
        Button(lib.t("retry")) { Task { await store.loadProducts() } }
            .buttonStyle(.borderedProminent).tint(Color(hex:0xF7F4EC)).foregroundStyle(Color(hex:0x14453D))
            .disabled(store.loadingProducts)
    }

    private func planCard(_ plan: SubscriptionPlan, _ product: Product) -> some View {
        let annual = plan == .yearly
        let selected = selectedPlan == plan
        let gold = Color(hex:0xFFCD83)
        return Button { selectedPlan = plan } label: {
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    Image(systemName:selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? gold : .white)
                    Text(lib.t(annual ? "yearly" : "monthly")).font(.inter(16,true))
                    Spacer(minLength:0)
                    if annual {
                        Text(lib.t("best_value")).font(.inter(12,true)).padding(.horizontal,9).padding(.vertical,5)
                            .foregroundStyle(Color(hex:0x14453D)).background(gold,in:Capsule())
                    }
                }
                Text(product.displayPrice + lib.t(annual ? "per_year" : "per_month")).font(.inter(21,true))
                if annual && store.eligibleForTrial {
                    Text(String(format:lib.t("trial_then"),product.displayPrice)).font(.inter(14))
                }
            }.multilineTextAlignment(.leading).padding(13)
                .background(.white.opacity(selected ? 0.12 : 0.04),in:RoundedRectangle(cornerRadius:15))
                .overlay(RoundedRectangle(cornerRadius:15).stroke(selected ? gold : .white.opacity(0.4),lineWidth:selected ? 2 : 1))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    func choice(_ icon: String,_ label: String,_ subtitle: String,_ selected: Bool) -> some View {
        HStack(spacing:12) {
            Image(systemName:icon).font(.title3).capsule()
            VStack(alignment:.leading,spacing:5) {
                Text(label).font(.inter(15,true)).foregroundStyle(Color.ink)
                Text(subtitle).font(.inter(12)).foregroundStyle(.secondary)
            }
            Spacer()
            if selected { Image(systemName:"checkmark.circle.fill").font(.title3) }
        }.multilineTextAlignment(.leading)
    }
}
