import Foundation

public enum PortfolioPeriod: String, CaseIterable, Identifiable, Sendable {
    case month = "1M", quarter = "3M", halfYear = "6M", all = "Tudo"
    public var id: String { rawValue }
    public var months: Int? {
        switch self { case .month: 1; case .quarter: 3; case .halfYear: 6; case .all: nil }
    }
}

public enum PortfolioTimeline {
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
