import StoreKit
import UIKit

/// Stamped Plus: a yearly or monthly subscription, or a one-time lifetime unlock.
/// Uses StoreKit 2. Purchases are checked on the device by StoreKit itself.
@MainActor
final class Store {
    static let yearly = "com.liamwinckel.stamped.plus.yearly"
    static let monthly = "com.liamwinckel.stamped.plus.monthly"
    static let lifetime = "com.liamwinckel.stamped.plus.lifetime"
    static let ids = [yearly, monthly, lifetime]

    /// Called when Plus turns on or off (a purchase, renewal, refund or expiry).
    var onChange: ((Bool) -> Void)?
    private(set) var isPlus = UserDefaults.standard.bool(forKey: "plus.active")
    private var products: [Product] = []
    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { [weak self] in
            await self?.load()
            await self?.refresh()
        }
    }

    private func load() async {
        guard products.isEmpty else { return }
        if let found = try? await Product.products(for: Self.ids) {
            products = Self.ids.compactMap { id in found.first { $0.id == id } }
        }
    }

    /// Works out whether Plus is active from the App Store's current entitlements.
    func refresh(keepOn: Bool = false) async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, Self.ids.contains(t.productID), t.revocationDate == nil {
                if let expiry = t.expirationDate, expiry < Date() { continue }
                active = true
            }
        }
        // Fallback: the latest transaction for each product, in case the
        // entitlement list hasn't caught up yet.
        if !active {
            for id in Self.ids {
                if let result = await Transaction.latest(for: id), case .verified(let t) = result,
                   t.revocationDate == nil, (t.expirationDate ?? .distantFuture) > Date() {
                    active = true; break
                }
            }
        }
        if keepOn && !active { return }
        setPlus(active)
    }

    private func setPlus(_ active: Bool) {
        guard active != isPlus else { return }
        isPlus = active
        UserDefaults.standard.set(active, forKey: "plus.active")
        onChange?(active)
    }

    private static func days(_ period: Product.SubscriptionPeriod) -> Int {
        switch period.unit {
        case .day: return period.value
        case .week: return period.value * 7
        case .month: return period.value * 30
        case .year: return period.value * 365
        @unknown default: return period.value
        }
    }

    /// Plus status and the products with their local prices, for the paywall.
    func info() async -> [String: Any] {
        await load()
        var list: [[String: Any]] = []
        for p in products {
            var d: [String: Any] = [
                "id": p.id,
                "price": p.displayPrice,
                "value": NSDecimalNumber(decimal: p.price).doubleValue,
                "name": p.displayName
            ]
            if let sub = p.subscription {
                d["period"] = sub.subscriptionPeriod.unit == .year ? "year" : "month"
                if let intro = sub.introductoryOffer, intro.paymentMode == .freeTrial {
                    if await sub.isEligibleForIntroOffer { d["trialDays"] = Self.days(intro.period) }
                }
            } else {
                d["period"] = "lifetime"
            }
            // Formats per-month prices in the same currency as the App Store.
            d["perMonth"] = p.subscription?.subscriptionPeriod.unit == .year
                ? (p.price / 12).formatted(p.priceFormatStyle) : nil
            list.append(d)
        }
        return ["plus": isPlus, "products": list]
    }

    func buy(_ id: String, in scene: UIScene? = nil) async -> String {
        await load()
        guard let product = products.first(where: { $0.id == id }) else { return "error:That plan isn't available from the App Store right now." }
        do {
            // Tie the App Store sheet to the app's window. Without a scene,
            // a UIKit app can fail to show the confirmation sheet.
            let result: Product.PurchaseResult
            if #available(iOS 17.0, *), let scene {
                result = try await product.purchase(confirmIn: scene)
            } else {
                result = try await product.purchase()
            }
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else { return "error:The App Store couldn't verify the purchase." }
                await transaction.finish()
                // Trust the verified transaction straight away. The entitlement list
                // can lag a moment behind a fresh purchase, which left Plus locked.
                if transaction.revocationDate == nil { setPlus(true) }
                await refresh(keepOn: true)
                return "ok"
            case .pending: return "pending"
            case .userCancelled: return "cancelled"
            @unknown default: return "unknown"
            }
        } catch {
            NSLog("Stamped Plus purchase failed: \(error)")
            return "error:" + error.localizedDescription
        }
    }

    func restore() async -> Bool {
        try? await AppStore.sync()
        await refresh()
        return isPlus
    }

    func manage(in scene: UIWindowScene?) async {
        if let scene { try? await AppStore.showManageSubscriptions(in: scene) }
    }
}
