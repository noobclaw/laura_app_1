import SwiftUI
import StoreKit

enum Tier: String, CaseIterable {
    case annual, monthly, lifetime
    var id: String { "com.lauraco.panlio.pro." + rawValue }
    func cta(_ eligible: Bool) -> String {
        if self == .lifetime { return "unlock" }
        return self == .annual && eligible ? "trial_cta" : "subscribe"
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
        if defaults.double(forKey:"until") > Date().timeIntervalSince1970 {
            active = Tier(rawValue:defaults.string(forKey:"tier") ?? "")
        }
    }
    func start() async {
        if listener == nil {
            listener = Task { [weak self] in
                for await event in StoreKit.Transaction.updates {
                    guard case let .verified(t) = event, Tier.allCases.contains(where:{ $0.id == t.productID }) else { continue }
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
            let fetched = try await Product.products(for:Tier.allCases.map(\.id))
            for tier in Tier.allCases { prices[tier] = fetched.first { $0.id == tier.id } }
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
    nonisolated static func valid(revoked: Date?, expiration: Date?, lifetime: Bool, now: Date = Date()) -> Bool {
        revoked == nil && (lifetime || (expiration ?? .distantPast) > now)
    }
    func refresh() async {
        generation += 1
        let ticket = generation
        var best: Tier?, end = Date.distantPast
        for await event in StoreKit.Transaction.currentEntitlements {
            guard case let .verified(t) = event, !t.isUpgraded,
                  let tier = Tier.allCases.first(where:{ $0.id == t.productID }),
                  Self.valid(revoked:t.revocationDate,expiration:t.expirationDate,lifetime:tier == .lifetime) else { continue }
            let date = t.expirationDate ?? .distantFuture
            if date > end { best = tier; end = date }
        }
        guard ticket == generation else { return }
        active = best
        defaults.set(end.timeIntervalSince1970,forKey:"until")
        defaults.set(best?.rawValue,forKey:"tier")
        expiry?.cancel()
        if best != nil && best != .lifetime {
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
            case .success(.verified(let transaction)):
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
