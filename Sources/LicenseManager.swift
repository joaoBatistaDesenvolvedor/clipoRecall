import StoreKit
import Foundation

@MainActor
final class LicenseManager: ObservableObject {
    static let shared   = LicenseManager()
    static let productID  = "com.local.cliprecall.pro"
    static let freeLimit  = 20

    @Published private(set) var isPro     = false
    @Published private(set) var isLoading = false

    private var cachedProduct: Product?

    private init() {
        Task { await restoreEntitlements() }
        Task { await listenForTransactions() }
    }

    var itemLimit: Int { isPro ? 300 : Self.freeLimit }

    func fetchProduct() async -> Product? {
        if let cachedProduct { return cachedProduct }
        let products = (try? await Product.products(for: [Self.productID])) ?? []
        cachedProduct = products.first
        return cachedProduct
    }

    func purchase() async {
        isLoading = true
        defer { isLoading = false }
        guard let p = await fetchProduct(),
              let result = try? await p.purchase() else { return }
        if case .success(let v) = result, case .verified(let tx) = v {
            await tx.finish()
            isPro = true
        }
    }

    func restoreEntitlements() async {
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.productID == Self.productID {
                isPro = true
                return
            }
        }
    }

    private func listenForTransactions() async {
        for await result in Transaction.updates {
            if case .verified(let tx) = result, tx.productID == Self.productID {
                await tx.finish()
                isPro = true
            }
        }
    }
}
