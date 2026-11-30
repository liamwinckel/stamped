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
    func refresh() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, Self.ids.contains(t.productID), t.revocationDate == nil {
                if let expiry = t.expirationDate, expiry < Date() { continue }
                active = true
            }
        }
        if active != isPlus {
            isPlus = active
            UserDefaults.standard.set(active, forKey: "plus.active")
            onChange?(active)
        }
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

    func buy(_ id: String) async -> String {
        await load()
        guard let product = products.first(where: { $0.id == id }) else { return "unavailable" }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else { return "unverified" }
                await transaction.finish()
                await refresh()
                return "ok"
            case .pending: return "pending"
            case .userCancelled: return "cancelled"
            @unknown default: return "unknown"
            }
        } catch {
            return "error"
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
