import Foundation

public struct IncomeSimulation: Codable, Equatable, Sendable {
    public enum Method: String, Codable, CaseIterable, Identifiable, Sendable {
        case accumulation, distributions, withdrawals, retirementBond, educationBond
        public var id: Self { self }
        public var title: String {
            switch self {
            case .accumulation: "Acumulação"
            case .distributions: "Proventos"
            case .withdrawals: "Vendas programadas"
            case .retirementBond: "Tesouro RendA+"
            case .educationBond: "Tesouro Educa+"
            }
        }
        fileprivate var installments: Int? {
            switch self { case .retirementBond: 240; case .educationBond: 60; default: nil }
        }
    }

    public struct Allocation: Identifiable, Codable, Equatable, Sendable {
        public var id = UUID()
        public var name: String
        public var exposure: InvestmentExposure
        public var percent: Decimal
        public var method: Method
        public var annualCashPercent: Decimal?
        public var reinvestPercent: Decimal = 0
        public var annualRealGrowthPercent: Decimal = 0
        public var conversion: Date?
        public var unitPrice: Decimal?
        public var netInstallmentPerUnit: Decimal?
        public var monthlyInstallment: Decimal?

        public init(name: String, exposure: InvestmentExposure = .other, percent: Decimal,
                    method: Method = .accumulation, annualCashPercent: Decimal? = nil) {
            self.name = name; self.exposure = exposure; self.percent = percent
            self.method = method; self.annualCashPercent = annualCashPercent
        }

        public func estimatedInstallment(for investment: Decimal) -> Decimal? {
            if let monthlyInstallment {
                return monthlyInstallment.isFinite && monthlyInstallment > 0 ? monthlyInstallment : nil
            }
            guard let price = unitPrice, let net = netInstallmentPerUnit,
                  price.isFinite, price > 0, net.isFinite, net > 0 else { return nil }
            return investment / price * net
        }
    }

    public struct Month: Identifiable, Sendable {
        public var distributions: Decimal = 0
        public var withdrawals: Decimal = 0
        public var installments: Decimal = 0
        public var balance: Decimal = 0
        public let date: Date
        public var id: Date { date }
        public var total: Decimal { distributions + withdrawals + installments }
    }

    public struct Result: Sendable {
        public let months: [Month]
        public let missing: [String]
        public let firstMonthByAllocation: [UUID: Decimal]
    }

    public var capital: Decimal
    public var start: Date
    public var allocations: [Allocation]
    public var equityShock: Decimal = 0

    public init(capital: Decimal = 0, start: Date = Date(), allocations: [Allocation] = []) {
        self.capital = capital; self.start = start; self.allocations = allocations
    }

    public var allocationTotal: Decimal { allocations.reduce(0) { $0 + $1.percent } }

    public func calculate(monthCount: Int? = nil) -> Result? {
        guard capital.isFinite, capital > 0, capital <= 1_000_000_000_000,
              allocations.count <= 32,
              allocations.allSatisfy({ $0.percent.isFinite && (0...100).contains($0.percent) }),
              allocationTotal == 100, equityShock.isFinite, (0...100).contains(equityShock) else { return nil }
        let calendar = JourneyEngine.calendar
        let base = JourneyEngine.monthStart(start)
        let horizon = allocations.reduce(360) { limit, row in
            guard row.percent > 0, let installments = row.method.installments, let conversion = row.conversion else { return limit }
            let first = JourneyEngine.monthStart(conversion)
            let delay = calendar.dateComponents([.month], from: base, to: first).month ?? 0
            // Keep the first month after the final installment visible.
            return max(limit, min(1_200, delay + installments + 1))
        }
        let count = monthCount ?? horizon
        guard (1...1_200).contains(count) else { return nil }
        var months = (0..<count).compactMap { calendar.date(byAdding: .month, value: $0, to: base).map { Month(date: $0) } }
        var missing: [String] = []
        var firstMonth: [UUID: Decimal] = [:]

        for row in allocations where row.percent > 0 {
            if Task.isCancelled { return nil }
            let isEquity = [.globalEquity, .brazilEquity].contains(row.exposure)
            let investment = capital * row.percent / 100 * (isEquity ? 1 - equityShock / 100 : 1)
            if let installments = row.method.installments {
                guard let conversion = row.conversion, let payment = row.estimatedInstallment(for: investment) else {
                    missing.append(row.name)
                    continue
                }
                let first = JourneyEngine.monthStart(conversion)
                for index in months.indices {
                    let number = calendar.dateComponents([.month], from: first, to: months[index].date).month ?? 0
                    if (0..<installments).contains(number) { months[index].installments += payment }
                    let remaining = max(0, installments - max(0, number + 1))
                    months[index].balance += investment * Decimal(remaining) / Decimal(installments)
                    if index == 0 { firstMonth[row.id] = (0..<installments).contains(number) ? payment : 0 }
                }
                continue
            }

            let rate = row.annualCashPercent ?? 0
            let growth = row.annualRealGrowthPercent
            let isIncome = row.method != .accumulation
            guard rate.isFinite, (0...100).contains(rate),
                  row.reinvestPercent.isFinite, (0...100).contains(row.reinvestPercent),
                  growth.isFinite, (-99...50).contains(growth),
                  !isIncome || row.annualCashPercent != nil
            else {
                missing.append(row.name)
                continue
            }
            let monthlyGrowth = Decimal(pow(1 + FinancialFormat.double(growth) / 100, 1.0 / 12.0) - 1)
            var balance = investment
            for index in months.indices {
                let cashBase = row.method == .withdrawals ? investment : balance
                let generated = isIncome ? cashBase * rate / 1200 : 0
                balance += balance * monthlyGrowth
                let distributable = generated * (1 - row.reinvestPercent / 100)
                var cash = Decimal.zero
                switch row.method {
                case .distributions:
                    cash = distributable
                    months[index].distributions += cash
                    balance += generated - cash
                case .withdrawals:
                    cash = min(balance, distributable)
                    months[index].withdrawals += cash
                    balance -= cash
                default: break
                }
                months[index].balance += balance
                if index == 0 { firstMonth[row.id] = cash }
            }
        }
        return .init(months: months, missing: missing, firstMonthByAllocation: firstMonth)
    }
}
