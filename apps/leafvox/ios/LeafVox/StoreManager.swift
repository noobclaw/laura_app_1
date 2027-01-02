import Combine
import StoreKit
import UIKit

enum SubscriptionPlan: String, CaseIterable {
    case yearly = "com.lauraco.leafvox.pro_yearly"
    case monthly = "com.lauraco.leafvox.pro_monthly"
}

@MainActor final class StoreManager: ObservableObject {
    nonisolated static let yearlyProductID = "com.lauraco.leafvox.pro_yearly"
    nonisolated static let monthlyProductID = "com.lauraco.leafvox.pro_monthly"
    nonisolated static let productIDs = [yearlyProductID, monthlyProductID]

    nonisolated static func isEntitlementValid(productID: String, revoked: Date?, expiration: Date?,
                                               isUpgraded: Bool, now: Date = Date()) -> Bool {
        productIDs.contains(productID) && revoked == nil && !isUpgraded && (expiration ?? .distantPast) > now
    }

    @Published private(set) var products: [SubscriptionPlan: Product] = [:]
    @Published private(set) var activePlan: SubscriptionPlan?
    var pro: Bool { activePlan != nil }
    @Published private(set) var eligibleForTrial = false
    @Published private(set) var loadingProducts = true
    @Published private(set) var purchasing = false
    @Published private(set) var restoring = false
    @Published var statusKey: String?
    @Published var failed = false

    private let defaults = UserDefaults.standard
    private let planKey = "subscription.plan"
    private let expirationKey = "subscription.expiration"
    private var expiryTask: Task<Void, Never>?
    private var refreshVersion = 0
    private var fetchingProducts = false

    init() {
        let expiration = defaults.double(forKey: expirationKey)
        if expiration > Date().timeIntervalSince1970, let raw = defaults.string(forKey: planKey),
           let plan = SubscriptionPlan(rawValue: raw) {
            activePlan = plan
            scheduleExpiry(Date(timeIntervalSince1970: expiration))
        }
    }

    private func scheduleExpiry(_ expiration: Date) {
        expiryTask?.cancel()
        expiryTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, expiration.timeIntervalSinceNow))) }
            catch { return }
            guard !Task.isCancelled else { return }
            self?.expiryTask = nil
            await self?.refresh()
        }
    }

    private func valid(_ tx: StoreKit.Transaction) -> Bool {
        Self.isEntitlementValid(productID: tx.productID, revoked: tx.revocationDate,
                                expiration: tx.expirationDate, isUpgraded: tx.isUpgraded)
    }

    func refresh() async {
        refreshVersion += 1
        let version = refreshVersion
        var newest: StoreKit.Transaction?
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let tx) = result, valid(tx),
               let expiration = tx.expirationDate, expiration > (newest?.expirationDate ?? .distantPast) {
                newest = tx
            }
        }
        guard version == refreshVersion else { return }
        if let tx = newest, valid(tx), let expiration = tx.expirationDate,
           let plan = SubscriptionPlan(rawValue: tx.productID) {
            activePlan = plan
            defaults.set(plan.rawValue, forKey: planKey)
            defaults.set(expiration.timeIntervalSince1970, forKey: expirationKey)
            scheduleExpiry(expiration)
        } else {
            expiryTask?.cancel()
            expiryTask = nil
            activePlan = nil
            defaults.removeObject(forKey: planKey)
            defaults.removeObject(forKey: expirationKey)
        }
    }

    func loadProducts() async {
        guard !fetchingProducts else { return }
        fetchingProducts = true
        loadingProducts = true
        defer {
            loadingProducts = false
            fetchingProducts = false
        }
        do {
            let results = try await Product.products(for: Self.productIDs)
            var available: [SubscriptionPlan: Product] = [:]
            for product in results where product.type == .autoRenewable {
                if let plan = SubscriptionPlan(rawValue: product.id) { available[plan] = product }
            }
            var trial = false
            if let yearly = available[.yearly], let sub = yearly.subscription,
               let offer = sub.introductoryOffer, offer.paymentMode == .freeTrial,
               (offer.period.unit == .week && offer.period.value == 1) ||
               (offer.period.unit == .day && offer.period.value == 7) {
                trial = await sub.isEligibleForIntroOffer
            }
            products = available
            eligibleForTrial = trial
        } catch {
            // A retry for a missing plan can fail while the other plan is still available.
            if products.isEmpty { eligibleForTrial = false }
        }
    }

    func observe() async {
        await refresh()
        await loadProducts()
        for await update in StoreKit.Transaction.updates {
            guard case .verified(let tx) = update, Self.productIDs.contains(tx.productID) else { continue }
            // Revocations and upgrades also require a full reconciliation.
            if valid(tx) { eligibleForTrial = false }
            await refresh()
            await tx.finish()
        }
    }

    func buy(_ plan: SubscriptionPlan) async {
        guard !purchasing else { return }
        purchasing = true
        defer { purchasing = false }
        if products[plan] == nil { await loadProducts() }
        guard let product = products[plan] else { failed = true; return }
        do {
            switch try await product.purchase() {
            case .success(.verified(let tx)):
                let accepted = valid(tx)
                await refresh()
                if accepted { eligibleForTrial = false } else { failed = true }
                await tx.finish()
            case .success(.unverified): failed = true
            case .pending: statusKey = "pending"
            case .userCancelled: break
            @unknown default: failed = true
            }
        } catch { failed = true }
    }

    func restore() async {
        guard !restoring else { return }
        restoring = true
        defer { restoring = false }
        do {
            try await AppStore.sync()
            await refresh()
            statusKey = pro ? "active_pro" : "no_purchase"
        } catch { failed = true }
    }

    func manageSubscriptions() async {
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) {
            do {
                try await AppStore.showManageSubscriptions(in: scene)
                await refresh()
                return
            } catch { /* Fall back to the account page below. */ }
        }
        let url = URL(string: "https://apps.apple.com/account/subscriptions")!
        if !(await UIApplication.shared.open(url)) { failed = true }
    }
}
