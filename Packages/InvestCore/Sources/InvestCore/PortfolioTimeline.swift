import Foundation

public enum PortfolioPeriod: String, CaseIterable, Identifiable, Sendable {
    case month = "1M", quarter = "3M", halfYear = "6M", all = "Tudo"
    public var id: String { rawValue }
    public var months: Int? {
        switch self { case .month: 1; case .quarter: 3; case .halfYear: 6; case .all: nil }
    }
}

public struct ImportWealthMilestone: Codable, Sendable {
    public struct Balance: Codable, Sendable {
        public let amount: Decimal
        public let isPartial: Bool
        public let previousAmount: Decimal?
    }

    public let id: UUID
    public let provider: ImportProvider
    public let isPosition: Bool
    var individual: Balance?
    var family: Balance?
    var members: [String: Balance]

    public var title: String { provider.title + (isPosition ? " · Posições" : " · Movimentações") }
}

public enum PortfolioTimeline {
    public struct ImportPoint: Identifiable, Sendable {
        public let snapshot: ValuationSnapshot
        public let filename: String
        public let statementDate: Date?
        public let previousAmount: Decimal?
        public var id: UUID { snapshot.id }
    }

    static func captureImport(_ preview: ImportPreview, before: Portfolio, after: inout Portfolio, ownerID: String? = nil) {
        guard let index = after.imports.firstIndex(where: { $0.id == preview.fingerprint }) else { return }
        if preview.isPosition {
            guard !preview.positions.isEmpty || !preview.removedPositionIDs.isEmpty else { return }
        } else {
            let trades = Set(preview.movements.lazy.filter { movement in
                switch movement.kind {
                case .buy, .sell: return true
                case .transfer:
                    return preview.provider == .b3 && B3Importer.normalize(movement.description).contains("liquidacao")
                default: return false
                }
            }.map(\.id))
            guard !trades.isEmpty else { return }
            let existing = Dictionary(before.movements.lazy.filter { trades.contains($0.id) }.map { ($0.id, $0) },
                                      uniquingKeysWith: { _, last in last })
            guard after.movements.contains(where: { trades.contains($0.id) && existing[$0.id] != $0 }) else { return }
        }

        func valuationOnly(_ source: Portfolio) -> Portfolio {
            var source = source
            source.movements = []
            source.history = []
            source.imports = []
            source.wealthState.entries = []
            source.wealthState.costEvents = []
            source.wealthState.journal = []
            return source
        }
        let currentValuation = valuationOnly(after)
        let previousValuation = valuationOnly(before)
        let date = after.imports[index].importedAt
        func balance(_ scope: FamilyScope) -> ImportWealthMilestone.Balance? {
            func summary(_ source: Portfolio) -> WealthSummary {
                JourneyEngine.assets(JourneyEngine.scoped(source, scope),
                                     selectedOwners: JourneyEngine.ownerIDs(source, scope: scope), now: date)
            }
            let wealth = summary(currentValuation)
            guard wealth.knownNet.isFinite else { return nil }
            let previous = summary(previousValuation)
            let hasPrevious = previous.knownNet.isFinite
                && (previous.assets.contains(where: { $0.value != nil }) || previous.debt > 0)
            return .init(amount: wealth.knownNet, isPartial: wealth.isPartial, previousAmount: hasPrevious ? previous.knownNet : nil)
        }
        var milestone = ImportWealthMilestone(id: UUID(), provider: preview.provider, isPosition: preview.isPosition,
                                             individual: nil, family: nil, members: [:])
        if let ownerID, let family = after.family {
            milestone.family = balance(.family)
            var owners: Set<String> = [ownerID]
            for position in preview.positions {
                owners.formUnion((family.assignments["position:" + position.id] ?? []).map(\.personID))
            }
            for person in family.people where !person.inactive && owners.contains(person.id) {
                milestone.members[person.id] = balance(.person(person.id))
            }
        } else {
            milestone.individual = balance(.family)
        }
        after.imports[index].wealthMilestone = milestone
    }

    public static func importPoints(in portfolio: Portfolio, scope: FamilyScope) -> [ImportPoint] {
        portfolio.imports.compactMap { record in
            guard let mark = record.wealthMilestone else { return nil }
            let balance: ImportWealthMilestone.Balance?
            if portfolio.family == nil {
                balance = mark.individual
            } else {
                switch scope {
                case .family: balance = mark.family
                case .person(let person): balance = mark.members[person]
                }
            }
            guard let balance else { return nil }
            var snapshot = ValuationSnapshot(date: record.importedAt, total: balance.amount,
                                             source: mark.title, isPartial: balance.isPartial)
            snapshot.id = mark.id
            return ImportPoint(snapshot: snapshot, filename: record.name, statementDate: mark.isPosition ? record.asOf : nil,
                               previousAmount: balance.previousAmount)
        }
    }

    public static func combining(_ observations: [ValuationSnapshot], with imports: [ImportPoint]) -> [ValuationSnapshot] {
        let calendar = MarketClient.brazilCalendar
        let byDay = Dictionary(grouping: imports.map(\.snapshot)) { calendar.startOfDay(for: $0.date) }
        return observations.filter { point in
            let latest = byDay[calendar.startOfDay(for: point.date)]?
                .filter { $0.date <= point.date }.max { $0.date < $1.date }
            return latest?.total != point.total || latest?.isPartial != point.isPartial
        } + imports.map(\.snapshot)
    }

    /// Keep the latest observation of each day. Each file contains one ownership scope.
    public static func recordNetWorth(_ wealth: WealthSummary, at date: Date, in history: inout [ValuationSnapshot]) -> Bool {
        guard wealth.knownNet.isFinite, wealth.assets.contains(where: { $0.value != nil }) || wealth.debt > 0 else {
            return false
        }
        let calendar = MarketClient.brazilCalendar
        if let last = history.last, date <= last.date || calendar.isDate(last.date, inSameDayAs: date) {
            guard date >= last.date, last.total != wealth.knownNet || last.isPartial != wealth.isPartial else { return false }
            history[history.count - 1].total = wealth.knownNet
            history[history.count - 1].isPartial = wealth.isPartial
            history[history.count - 1].date = date
        } else {
            history.append(.init(date: date, total: wealth.knownNet, source: "Patrimônio registrado", isPartial: wealth.isPartial))
        }
        return true
    }
    /// Use the latest recorded position as the reference, including when the device is offline.
    public static func points(_ history: [ValuationSnapshot], period: PortfolioPeriod) -> [ValuationSnapshot] {
        let sorted = history.sorted { $0.date < $1.date }
        guard let months = period.months, let latest = sorted.last else { return sorted }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        guard let cutoff = calendar.date(byAdding: .month, value: -months, to: latest.date) else { return sorted }
        return sorted.filter { $0.date >= cutoff }
    }
    /// Balance change includes deposits, withdrawals and valuation; it is not investment return.
    public static func balanceChange(_ points: [ValuationSnapshot]) -> Decimal? {
        let sorted = points.sorted { $0.date < $1.date }
        guard sorted.count > 1, let first = sorted.first, let last = sorted.last, first.date < last.date else { return nil }
        return last.total - first.total
    }
}
