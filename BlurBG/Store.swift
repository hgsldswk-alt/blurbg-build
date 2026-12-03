import Foundation
import Security
import StoreKit
import SwiftUI

enum Launch {
    static let args = ProcessInfo.processInfo.arguments
    #if DEBUG
    static let seed = args.contains("-seed")
    static let screenshots = seed && args.contains("-screenshots")
    static let pro = seed && args.contains("-pro")
    static let freshInstall = args.contains("-fresh")
    #else
    static let seed = false
    static let screenshots = false
    static let pro = false
    static let freshInstall = false
    #endif
}

enum TasteVault {
    private static let key: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.hgsldswk.blurbg",
        kSecAttrAccount as String: "used-premium-features",
    ]

    static func read() -> Set<Feature> {
        if Launch.seed { return [] }
        var query = key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return [] }
        return (try? JSONDecoder().decode(Set<Feature>.self, from: data)) ?? []
    }

    static func save(_ features: Set<Feature>) {
        guard !Launch.seed, let data = try? JSONEncoder().encode(features) else { return }
        let attributes = [kSecValueData as String: data]
        if SecItemUpdate(key as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            var item = key
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}

struct Ledger: Codable {
    var tasted: Set<Feature> = []
    var saved = 0
    var days: Set<String> = []
    var sources: Set<String> = []
    var dismissedMilestone = false
    var ratedVersions: Set<String> = []
    var sawOffer = false

    func allows(_ features: Set<Feature>, pro: Bool) -> Bool {
        pro || features.isDisjoint(with: self.tasted)
    }

    mutating func success(_ features: Set<Feature>, pro: Bool, day: String, source: String? = nil) {
        if !pro { self.tasted.formUnion(features) }
        if let source {
            if self.sources.insert(source).inserted { self.saved += 1 }
        } else {
            self.saved += 1
        }
        self.days.insert(day)
    }

    var milestoneDue: Bool { self.saved >= 10 && !self.dismissedMilestone }

    func shouldRate(version: String) -> Bool {
        self.saved >= 2 && self.days.count >= 2 && !self.ratedVersions.contains(version)
    }
}

@MainActor
final class Purchases: ObservableObject {
    static let productID = "com.hgsldswk.blurbg.pro"

    @Published private(set) var purchased = false
    @Published private(set) var product: Product?
    @Published private(set) var busy = false
    @Published var message: String?

    private var listener: Task<Void, Never>?

    var hasPro: Bool { Launch.pro || self.purchased }
    var displayPrice: String? { Launch.seed ? "$2.99" : self.product?.displayPrice }

    func start() async {
        guard self.listener == nil, !Launch.seed else { return }
        self.listener = Task { [weak self] in
            for await update in StoreKit.Transaction.updates {
                if case .verified(let transaction) = update { await self?.apply(transaction) }
            }
        }
        await self.refresh()
        await self.load()
    }

    private func refresh() async {
        var owned = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        self.purchased = owned
    }

    func load() async {
        guard !Launch.seed, self.product == nil else { return }
        self.product = try? await Product.products(for: [Self.productID]).first
    }

    func buy() async {
        guard !self.busy else { return }
        if self.product == nil { await self.load() }
        guard let product = self.product else { self.message = L.t("purchase.catalog"); return }
        self.busy = true
        self.message = nil
        defer { self.busy = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)): await self.apply(transaction)
            case .success(.unverified): self.message = L.t("purchase.verify")
            case .pending: self.message = L.t("purchase.pending")
            case .userCancelled: break
            @unknown default: self.message = L.t("purchase.verify")
            }
        } catch { self.message = L.t("purchase.error") }
    }

    func restore() async {
        guard !self.busy, !Launch.seed else { return }
        self.busy = true
        defer { self.busy = false }
        do {
            try await AppStore.sync()
            await self.refresh()
            self.message = L.t(self.hasPro ? "purchase.restored" : "purchase.none")
        } catch { self.message = L.t("purchase.restoreError") }
    }

    private func apply(_ transaction: StoreKit.Transaction) async {
        guard transaction.productID == Self.productID else { return }
        self.purchased = transaction.revocationDate == nil
        await transaction.finish()
    }
}
