import Combine
import StoreKit
import UIKit

@MainActor final class StoreManager: ObservableObject {
    nonisolated static let yearlyProductID = "com.lauraco.leafvox.pro_yearly"

    nonisolated static func isEntitlementValid(productID: String, revoked: Date?, expiration: Date?,
                                               isUpgraded: Bool, now: Date = Date()) -> Bool {
        productID == yearlyProductID && revoked == nil && !isUpgraded && (expiration ?? .distantPast) > now
    }

    @Published private(set) var product: Product?
    @Published private(set) var pro = false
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
        if defaults.string(forKey: planKey) == Self.yearlyProductID,
           expiration > Date().timeIntervalSince1970 {
            pro = true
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
        if let tx = newest, valid(tx), let expiration = tx.expirationDate {
            pro = true
            eligibleForTrial = false
            defaults.set(Self.yearlyProductID, forKey: planKey)
            defaults.set(expiration.timeIntervalSince1970, forKey: expirationKey)
            scheduleExpiry(expiration)
        } else {
            expiryTask?.cancel()
            expiryTask = nil
            pro = false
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
        product = nil
        eligibleForTrial = false
        guard let products = try? await Product.products(for: [Self.yearlyProductID]),
              let yearly = products.first(where: { $0.id == Self.yearlyProductID && $0.type == .autoRenewable }),
              let sub = yearly.subscription,
              sub.subscriptionPeriod.unit == .year, sub.subscriptionPeriod.value == 1 else { return }

        if let offer = sub.introductoryOffer, offer.paymentMode == .freeTrial, offer.periodCount == 1,
           (offer.period.unit == .week && offer.period.value == 1) ||
           (offer.period.unit == .day && offer.period.value == 7) {
            let eligible = await sub.isEligibleForIntroOffer
            eligibleForTrial = eligible && !pro
        }
        product = yearly
    }

    func observe() async {
        await refresh()
        await loadProducts()
        for await update in StoreKit.Transaction.updates {
            guard case .verified(let tx) = update, tx.productID == Self.yearlyProductID else { continue }
            // Revocations and upgrades also require a full reconciliation.
            await refresh()
            await tx.finish()
        }
    }

    func buy() async {
        guard !purchasing, !pro, let product else { return }
        purchasing = true
        defer { purchasing = false }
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
