import SwiftUI
import StoreKit
import UIKit

@MainActor
final class StoreManager: ObservableObject {
    nonisolated static let yearlyProductID = "com.lauraco.cueweave.pro_yearly"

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
    @Published var notice: String?

    private var observer: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var productLoad: Task<Void, Never>?
    private var reconciliation: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        let until = defaults.double(forKey: "pro_until")
        if defaults.string(forKey: "pro_plan") == Self.yearlyProductID,
           until > Date().timeIntervalSince1970 {
            pro = true
            scheduleExpiry(Date(timeIntervalSince1970: until))
        }
        observer = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard case .verified(let item) = result, item.productID == Self.yearlyProductID else { continue }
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
        var latestExpiration = Date.distantPast
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let item) = result,
                  Self.isEntitlementValid(productID: item.productID, revoked: item.revocationDate,
                                          expiration: item.expirationDate, isUpgraded: item.isUpgraded),
                  let end = item.expirationDate else { continue }
            latestExpiration = max(latestExpiration, end)
        }
        guard latestExpiration > Date() else {
            clearEntitlement()
            return
        }
        pro = true
        eligibleForTrial = false
        UserDefaults.standard.set(Self.yearlyProductID, forKey: "pro_plan")
        UserDefaults.standard.set(latestExpiration.timeIntervalSince1970, forKey: "pro_until")
        scheduleExpiry(latestExpiration)
    }

    private func clearEntitlement() {
        expiry?.cancel()
        expiry = nil
        pro = false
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
                let fetched = try await Product.products(for: [Self.yearlyProductID])
                let annual = fetched.first { item in
                    item.id == Self.yearlyProductID && item.type == .autoRenewable &&
                        item.subscription?.subscriptionPeriod.value == 1 &&
                        item.subscription?.subscriptionPeriod.unit == .year
                }
                var eligible = false
                if let sub = annual?.subscription, let offer = sub.introductoryOffer,
                   offer.paymentMode == .freeTrial, offer.periodCount == 1,
                   (offer.period.unit == .week && offer.period.value == 1 ||
                    offer.period.unit == .day && offer.period.value == 7) {
                    eligible = await sub.isEligibleForIntroOffer
                }
                eligibleForTrial = eligible && !pro
                product = annual
            } catch {
                product = nil
                eligibleForTrial = false
            }
        }
        productLoad = load
        await load.value
    }

    func buy() async {
        guard !pro, !purchasing, !restoring, !loadingProducts else { return }
        guard let product else { notice = "store_error"; return }
        purchasing = true
        defer { purchasing = false }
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
