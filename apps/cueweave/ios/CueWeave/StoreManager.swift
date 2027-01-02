import SwiftUI
import StoreKit
import UIKit

enum SubscriptionPlan: String, CaseIterable {
    case yearly = "com.lauraco.cueweave.pro_yearly"
    case monthly = "com.lauraco.cueweave.pro_monthly"
}

@MainActor
final class StoreManager: ObservableObject {
    nonisolated static let yearlyProductID = "com.lauraco.cueweave.pro_yearly"
    nonisolated static let monthlyProductID = "com.lauraco.cueweave.pro_monthly"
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
    @Published var notice: String?

    private var observer: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var productLoad: Task<Void, Never>?
    private var reconciliation: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        let until = defaults.double(forKey: "pro_until")
        if until > Date().timeIntervalSince1970,
           let id = defaults.string(forKey: "pro_plan"), let plan = SubscriptionPlan(rawValue: id) {
            activePlan = plan
            scheduleExpiry(Date(timeIntervalSince1970: until))
        }
        observer = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard case .verified(let item) = result, Self.productIDs.contains(item.productID) else { continue }
                // Recheck the whole group even on revocation or upgrade. Another plan may still be active.
                await self?.refresh()
                await item.finish()
            }
        }
        Task {
            await refresh()
            await loadProducts()
        }
    }

    deinit {
        observer?.cancel()
        expiry?.cancel()
        productLoad?.cancel()
    }

    func refresh() async {
        // A foreground refresh can overlap checkout. Each caller must await its own snapshot.
        while let reconciliation { await reconciliation.value }
        let scan = Task {
            await reconcileEntitlements()
            reconciliation = nil
        }
        reconciliation = scan
        await scan.value
    }

    private func reconcileEntitlements() async {
        var latest: StoreKit.Transaction?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let item) = result,
                  Self.isEntitlementValid(productID: item.productID, revoked: item.revocationDate,
                                          expiration: item.expirationDate, isUpgraded: item.isUpgraded),
                  let end = item.expirationDate, end > (latest?.expirationDate ?? .distantPast) else { continue }
            latest = item
        }
        guard let item = latest, let plan = SubscriptionPlan(rawValue: item.productID),
              let end = item.expirationDate, end > Date() else {
            clearEntitlement()
            return
        }
        activePlan = plan
        eligibleForTrial = false
        UserDefaults.standard.set(plan.rawValue, forKey: "pro_plan")
        UserDefaults.standard.set(end.timeIntervalSince1970, forKey: "pro_until")
        scheduleExpiry(end)
    }

    private func clearEntitlement() {
        expiry?.cancel()
        expiry = nil
        activePlan = nil
        UserDefaults.standard.removeObject(forKey: "pro_plan")
        UserDefaults.standard.removeObject(forKey: "pro_until")
    }

    private func scheduleExpiry(_ end: Date) {
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow))) }
            catch { return }
            guard !Task.isCancelled, let self else { return }
            self.expiry = nil
            if end <= Date() { self.clearEntitlement() }
            await self.refresh()
        }
    }

    func loadProducts() async {
        if let productLoad { return await productLoad.value }
        loadingProducts = true
        let load = Task {
            defer {
                loadingProducts = false
                productLoad = nil
            }
            do {
                let fetched = try await Product.products(for: Self.productIDs)
                var available: [SubscriptionPlan: Product] = [:]
                for product in fetched {
                    guard let plan = SubscriptionPlan(rawValue: product.id), let sub = product.subscription,
                          sub.subscriptionPeriod.value == 1,
                          sub.subscriptionPeriod.unit == (plan == .yearly ? .year : .month) else { continue }
                    available[plan] = product
                }
                var eligible = false
                if let sub = available[.yearly]?.subscription, let offer = sub.introductoryOffer,
                   offer.paymentMode == .freeTrial, offer.periodCount == 1,
                   (offer.period.unit == .week && offer.period.value == 1 ||
                    offer.period.unit == .day && offer.period.value == 7) {
                    eligible = await sub.isEligibleForIntroOffer
                }
                eligibleForTrial = eligible && !pro
                products = available
            } catch {
                products = [:]
                eligibleForTrial = false
            }
        }
        productLoad = load
        await load.value
    }

    func buy(_ plan: SubscriptionPlan) async {
        guard !pro, !purchasing, !restoring else { return }
        purchasing = true
        defer { purchasing = false }
        if products[plan] == nil { await loadProducts() }
        guard !pro else { return }
        guard let product = products[plan] else { notice = "store_error"; return }
        do {
            switch try await product.purchase() {
            case .success(.verified(let item)):
                await refresh()
                await item.finish()
                notice = pro ? "unlocked" : "store_error"
            case .pending: notice = "pending"
            case .userCancelled: break
            default: notice = "store_error"
            }
        } catch { notice = "store_error" }
    }

    func restore() async {
        guard !restoring, !purchasing else { return }
        restoring = true
        defer { restoring = false }
        do {
            try await AppStore.sync()
            await refresh()
            notice = pro ? "unlocked" : "no_purchase"
        } catch { notice = "store_error" }
    }

    func manageSubscriptions() async {
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) {
            do {
                try await AppStore.showManageSubscriptions(in: scene)
                await refresh()
                return
            } catch { /* Open the account page below. */ }
        }
        await UIApplication.shared.open(URL(string: "https://apps.apple.com/account/subscriptions")!)
    }
}
