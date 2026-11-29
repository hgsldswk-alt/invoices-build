import Foundation
import Combine
import StoreKit
import Security

enum LegacyTrialMarker {
    static func existingStart() -> Date? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.hgsldswk.invoices.trial-start", kSecAttrAccount as String: "paid-era"]
        var item: CFTypeRef?
        let read = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { _, b in b }
        guard SecItemCopyMatching(read as CFDictionary, &item) == errSecSuccess,
              let bytes = item as? Data, let string = String(data: bytes, encoding: .utf8),
              let timestamp = Double(string), timestamp.isFinite else { return nil }
        return Date(timeIntervalSince1970: timestamp)
    }
}
@MainActor final class PurchaseStore: ObservableObject {
    @Published private(set) var products: [Product] = []
    @Published private(set) var loadingProducts = false
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    var onEntitlement: ((Bool, Date?) -> Void)?
    private var updates: Task<Void, Never>?
    private var refreshGeneration = 0
    var proID: String { Bundle.main.object(forInfoDictionaryKey: "InvoicesProProductID") as? String ?? "com.hgsldswk.invoices.pro" }
    var legacyTrialID: String { Bundle.main.object(forInfoDictionaryKey: "InvoicesLegacyTrialProductID") as? String ?? "com.hgsldswk.invoices.trial" }
    func startObserving() {
        guard !Launch.isFree else { return }
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self, case .verified(let transaction) = result else { continue }
                guard transaction.productID == self.proID || transaction.productID == self.legacyTrialID else { continue }
                await self.refresh(); await transaction.finish()
            }
        }
    }
    func loadProducts() async {
        guard !Launch.isFree, !loadingProducts, products.isEmpty else { return }
        loadingProducts = true
        defer { loadingProducts = false }
        error = nil
        do { products = try await Product.products(for: [proID]) }
        catch { self.error = L.t("The App Store is unavailable. Your invoices are still available.") }
    }
    func refresh() async {
        refreshGeneration += 1
        let generation = refreshGeneration
        var pro = false, trial: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil else { continue }
            if t.productID == proID { pro = true }
            if t.productID == legacyTrialID { trial = min(trial ?? t.originalPurchaseDate, t.originalPurchaseDate) }
        }
        if generation == refreshGeneration { onEntitlement?(pro, trial) }
    }
    func purchase(_ product: Product) async {
        guard !Launch.isFree, !busy, product.id == proID else { return }
        error = nil
        busy = true; defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result else { error = L.t("The purchase could not be verified."); return }
                await refresh(); await transaction.finish()
            case .pending: error = L.t("Purchase pending approval.")
            case .userCancelled: break
            @unknown default: break
            }
        } catch { self.error = L.t("Purchase failed. Please try again.") }
    }
    func restore() async {
        guard !Launch.isFree, !busy else { return }
        error = nil
        busy = true; defer { busy = false }
        do { try await AppStore.sync(); await refresh() } catch { self.error = L.t("Restore failed. Please try again.") }
    }
    deinit { updates?.cancel() }
}
