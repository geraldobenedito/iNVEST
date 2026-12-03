import Foundation
import InvestCore

struct PlanLocalState: Codable {
    var scenarios: [PlanScenario] = []
    var reviews: [PlanMonthReview] = []
    var references: [String: PlanFrozenReference] = [:]

    static func load(from file: URL) throws -> Self {
        guard FileManager.default.fileExists(atPath: file.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
    }

    @discardableResult
    static func update(_ file: URL, _ change: (inout Self) -> Void) throws -> Self {
        var state = try load(from: file)
        change(&state)
        var directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try JSONEncoder().encode(state).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return state
    }
}

struct PlanMonthReview: Codable, Identifiable {
    var month: Date
    var household: String
    var confirmedAt = Date()
    var wealth: Decimal
    var contributions: Decimal
    var income: Decimal

    var id: Date { month }
}

struct PlanFrozenReference: Codable {
    var date: Date
    var periods: [Period]

    struct Period: Codable {
        var date: Date
        var wealth: Decimal
        var contributions: Decimal
        var income: Decimal
    }

    init(_ report: StrategicPlanReport) {
        date = report.referenceDate
        periods = report.periods.dropFirst().map {
            Period(date: JourneyEngine.monthStart($0.date), wealth: Decimal($0.closingWealth),
                   contributions: Decimal($0.contributions),
                   income: Decimal($0.rent + $0.pension + $0.otherIncome + $0.financialIncome + ($0.scheduledCash ?? 0) - ($0.scheduledPrincipal ?? 0) - $0.costs))
        }
    }
}
