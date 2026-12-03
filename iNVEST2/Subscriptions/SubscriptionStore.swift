import Foundation
import Observation
import StoreKit

@MainActor @Observable
final class SubscriptionStore {
    static let productID = "xiz.iNVEST.annual"

    enum Access: Equatable {
        case checking, inactive, active
    }

    enum Trial {
        case eligible, ineligible, unconfirmed
    }

    enum Catalog {
        case idle, loading, ready(Product, trial: Trial), unavailable
    }

    private(set) var access: Access = .checking
    private(set) var catalog: Catalog = .idle
    private(set) var busy = false
    private(set) var message: String?
    @ObservationIgnored private var refreshGeneration = 0
    @ObservationIgnored private var catalogGeneration = 0
    @ObservationIgnored private var expirationCheck: Task<Void, Never>?

    var hasAccess: Bool {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--ui-testing") && !arguments.contains("--test-subscription") { return true }
        #endif
        return access == .active
    }

    func observeTransactions() async {
        for await result in Transaction.updates {
            guard case .verified(let transaction) = result, transaction.productID == Self.productID else { continue }
            await refreshAccess()
            await transaction.finish()
            if !hasAccess { Task { await loadCatalog() } }
        }
    }

    func refreshAccess() async {
        refreshGeneration += 1
        let generation = refreshGeneration
        var expiration: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.productID == Self.productID,
                  transaction.productType == .autoRenewable, transaction.revocationDate == nil,
                  !transaction.isUpgraded else { continue }
            if let date = transaction.expirationDate, date > Date() {
                expiration = date
            } else if let groupID = transaction.subscriptionGroupID {
                expiration = await Self.graceEnd(in: groupID, originalID: transaction.originalID)
            }
            if expiration != nil { break }
        }
        guard refreshGeneration == generation, !Task.isCancelled else { return }
        access = expiration == nil ? .inactive : .active
        expirationCheck?.cancel()
        expirationCheck = nil
        if let expiration {
            let seconds = max(1, min(86_400, expiration.timeIntervalSinceNow))
            expirationCheck = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                // Clear the handle before refreshing so the task cannot cancel itself.
                self?.expirationCheck = nil
                await self?.refreshAccess()
            }
        }
    }

    func observeSubscriptionStatus() async {
        for await status in Product.SubscriptionInfo.Status.updates {
            guard case .verified(let transaction) = status.transaction,
                  transaction.productID == Self.productID else { continue }
            await refreshAccess()
        }
    }

    func observeStorefront() async {
        for await _ in Storefront.updates {
            await refreshAccess()
            if case .idle = catalog { continue }
            Task { await loadCatalog() }
        }
    }

    func loadCatalog() async {
        catalogGeneration += 1
        let generation = catalogGeneration
        catalog = .loading
        let timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            guard let self, generation == catalogGeneration, case .loading = catalog else { return }
            catalogGeneration += 1
            catalog = .unavailable
        }
        defer {
            timeout.cancel()
            if generation == catalogGeneration, case .loading = catalog { catalog = .unavailable }
        }
        do {
            let products = try await Product.products(for: [Self.productID])
            guard let product = products.first(where: { $0.id == Self.productID }),
                  product.type == .autoRenewable, let subscription = product.subscription,
                  Self.isAnnual(subscription.subscriptionPeriod) else {
                if generation == catalogGeneration { catalog = .unavailable }
                return
            }
            let introductory = subscription.introductoryOffer
            let isOneMonthTrial = introductory?.paymentMode == .freeTrial
                && introductory?.period.unit == .month && introductory?.period.value == 1
                && introductory?.periodCount == 1
            guard generation == catalogGeneration, !Task.isCancelled else { return }
            if isOneMonthTrial {
                // The native purchase sheet will confirm eligibility if the separate lookup is slow.
                catalog = .ready(product, trial: .unconfirmed)
            }
            let usedTrial = await Self.usedIntroduction(in: subscription.subscriptionGroupID)
            let eligible = if usedTrial { false } else { await subscription.isEligibleForIntroOffer }
            guard generation == catalogGeneration, !Task.isCancelled else { return }
            // An eligible subscriber should see exactly the introductory terms offered by Apple.
            catalog = eligible && !isOneMonthTrial ? .unavailable
                : .ready(product, trial: eligible ? .eligible : .ineligible)
        } catch {
            if generation == catalogGeneration && !Task.isCancelled { catalog = .unavailable }
        }
    }

    func purchase() async {
        guard !busy, !hasAccess, case .ready(let product, _) = catalog else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await refreshAccess()
                if transaction.productID == Self.productID { await transaction.finish() }
                if !hasAccess { message = "A Apple ainda está confirmando o acesso. Se necessário, toque em Restaurar compras." }
            case .success(.unverified):
                message = "A assinatura ainda não pôde ser verificada pela Apple. Tente restaurar a compra."
            case .pending:
                message = "A compra aguarda aprovação. O acesso será liberado após a confirmação da Apple."
            case .userCancelled:
                break
            @unknown default:
                message = "Confira o status da assinatura na sua Conta Apple."
            }
        } catch {
            message = "Não foi possível concluir a compra. Tente novamente pela App Store."
        }
    }

    func restore() async {
        guard !busy else { return }
        message = nil
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refreshAccess()
            if !hasAccess {
                message = "Nenhuma assinatura ativa foi encontrada nesta Conta Apple."
                Task { await loadCatalog() }
            } else {
                message = "Assinatura restaurada."
            }
        } catch {
            message = "A restauração não foi concluída. Confira sua Conta Apple e tente novamente."
        }
    }

    private static func graceEnd(in groupID: String, originalID: UInt64) async -> Date? {
        let statuses = (try? await Product.SubscriptionInfo.status(for: groupID)) ?? []
        for status in statuses where status.state == .inGracePeriod {
            guard case .verified(let transaction) = status.transaction, transaction.productID == productID,
                  transaction.originalID == originalID, transaction.revocationDate == nil,
                  case .verified(let renewal) = status.renewalInfo, let until = renewal.gracePeriodExpirationDate,
                  until > Date() else { continue }
            return until
        }
        return nil
    }

    private static func usedIntroduction(in groupID: String) async -> Bool {
        for await result in Transaction.all {
            guard case .verified(let transaction) = result, transaction.subscriptionGroupID == groupID else { continue }
            if #available(iOS 17.2, *) {
                if transaction.offer?.type == .introductory { return true }
            } else if transaction.offerType == .introductory {
                return true
            }
        }
        return false
    }

    private static func isAnnual(_ period: Product.SubscriptionPeriod) -> Bool {
        period.unit == .year && period.value == 1 || period.unit == .month && period.value == 12
    }
}
