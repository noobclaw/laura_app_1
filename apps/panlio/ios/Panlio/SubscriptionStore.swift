import SwiftUI
import StoreKit

enum Tier: String, CaseIterable {
    case annual
    var id: String { "com.lauraco.panlio.pro.annual" }
    func cta(_ eligible: Bool) -> String {
        eligible ? "trial_cta" : "subscribe"
    }
}
let privacyURL = URL(string:"https://256btc.com/privacy/")!
let termsURL = URL(string:"https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

@MainActor final class SubscriptionStore: ObservableObject {
    @Published private(set) var active: Tier?
    @Published private(set) var prices = [Tier:Product]()
    @Published private(set) var eligible = false
    @Published private(set) var loading = false
    @Published private(set) var fetching = true
    @Published private(set) var restoring = false
    @Published private(set) var restoreResult: String?
    @Published var failed = false
    private let defaults: UserDefaults
    private var listener: Task<Void,Never>?
    private var expiry: Task<Void,Never>?
    private var generation = 0
    var pro: Bool { active != nil }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.string(forKey:"tier") == Tier.annual.rawValue,
           defaults.double(forKey:"until") > Date().timeIntervalSince1970 {
            active = .annual
        }
    }
    func start() async {
        if listener == nil {
            listener = Task { [weak self] in
                for await event in StoreKit.Transaction.updates {
                    guard case let .verified(t) = event, t.productID == Tier.annual.id else { continue }
                    await self?.refresh()
                    await t.finish()
                }
            }
        }
        fetching = true
        failed = false
        defer { fetching = false }
        await refresh()
        do {
            let fetched = try await Product.products(for:[Tier.annual.id])
            prices[.annual] = fetched.first { product in
                guard product.id == Tier.annual.id, product.type == .autoRenewable,
                      let period = product.subscription?.subscriptionPeriod else { return false }
                return period.unit == .year && period.value == 1
            }
            await updateEligibility()
        } catch { failed = true }
    }
    func updateEligibility() async {
        eligible = false
        if let sub = prices[.annual]?.subscription, let intro = sub.introductoryOffer,
           intro.paymentMode == .freeTrial, intro.periodCount == 1,
           (intro.period.value == 1 && intro.period.unit == .week) || (intro.period.value == 7 && intro.period.unit == .day) {
            eligible = await sub.isEligibleForIntroOffer
        }
    }
    nonisolated static func valid(revoked: Date?, expiration: Date?, now: Date = Date()) -> Bool {
        guard revoked == nil, let expiration else { return false }
        return expiration > now
    }
    func refresh() async {
        generation += 1
        let ticket = generation
        var end = Date.distantPast
        for await event in StoreKit.Transaction.currentEntitlements {
            guard case let .verified(t) = event, t.productID == Tier.annual.id,
                  !t.isUpgraded, let date = t.expirationDate,
                  Self.valid(revoked:t.revocationDate,expiration:date) else { continue }
            end = max(end,date)
        }
        guard ticket == generation else { return }
        active = end > Date() ? .annual : nil
        defaults.set(end.timeIntervalSince1970,forKey:"until")
        defaults.set(active?.rawValue,forKey:"tier")
        expiry?.cancel()
        if pro {
            let delay = max(1,min(86400,end.timeIntervalSinceNow+1))
            expiry = Task { [weak self] in
                do { try await Task.sleep(nanoseconds:UInt64(delay*1e9)) } catch { return }
                await self?.refresh()
            }
        }
        await updateEligibility()
    }
    func buy(_ tier: Tier) async {
        guard !loading, !restoring, !pro, let product = prices[tier] else { return }
        loading = true; failed = false
        defer { loading = false }
        await refresh()
        guard !pro else { return }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(.verified(let transaction)) where transaction.productID == Tier.annual.id:
                await refresh()
                await transaction.finish()
            case .userCancelled, .pending: break
            default: failed = true
            }
        } catch { failed = true }
    }
    func restorePurchases() async {
        guard !restoring && !loading else { return }
        restoring = true
        restoreResult = nil
        defer { restoring = false }
        do {
            try await AppStore.sync()
            await refresh()
            failed = false
            restoreResult = pro ? "restored" : "none_restored"
        }
        catch { failed = true }
    }
    func showManageSubscriptions() async {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where:{ $0.activationState == .foregroundActive }) else { return }
        do { try await AppStore.showManageSubscriptions(in:scene); await refresh() } catch { failed = true }
    }
}
