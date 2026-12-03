import Foundation

public enum PaymentPattern: String, CaseIterable, Identifiable, Sendable {
    case variable, coupon, retirement, education, maturity, accumulation, unknown

    public var id: Self { self }

    public var title: String {
        switch self {
        case .variable: "Distribuição variável"
        case .coupon: "Cupom periódico"
        case .retirement: "RendA+ · 240 parcelas"
        case .education: "Educa+ · 60 parcelas"
        case .maturity: "Pagamento no vencimento"
        case .accumulation: "Acumulação"
        case .unknown: "Pagamento a conferir"
        }
    }

    public var installments: Int? {
        switch self { case .retirement: 240; case .education: 60; default: nil }
    }

    public static func detect(_ position: Position) -> Self {
        let name = B3Importer.normalize(position.name + " " + position.symbol)
        if name.contains("tesouro") || position.assetClass == .fixedIncome {
            if name.range(of: #"\b(renda\s*\+|renda\s*mais|renda\s+aposentadoria|renda\s+20[0-9]{2})"#,
                          options: .regularExpression) != nil { return .retirement }
            if name.range(of: #"\b(educa\s*\+|educa\s*mais|educa\s+20[0-9]{2})"#,
                          options: .regularExpression) != nil { return .education }
            if name.contains("juros semestrais") || name.contains("ntn-f") { return .coupon }
        }
        if ["WRLD11", "DIVO11"].contains(position.symbol.uppercased()) || position.brokerage?.isPrivatePension == true {
            return .accumulation
        }
        switch position.assetClass {
        case .fixedIncome: return position.maturity == nil ? .unknown : .maturity
        case .brazilStocks, .realEstate: return .variable
        case .global, .other: return .unknown
        }
    }

    public static func suggestedConversion(_ position: Position) -> Date? {
        guard let count = detect(position).installments else { return nil }
        let name = position.name + " " + position.symbol
        if let range = name.range(of: #"\b20[0-9]{2}\b"#, options: .regularExpression),
           let year = Int(name[range]) {
            return JourneyEngine.calendar.date(from: DateComponents(year: year, month: 1, day: 15))
        }
        guard let maturity = position.maturity else { return nil }
        return JourneyEngine.calendar.date(byAdding: .month, value: -(count - 1), to: maturity)
    }
}

public enum InvestmentExposure: String, CaseIterable, Codable, Identifiable, Sendable {
    case globalEquity, brazilFixedIncome, brazilEquity, realEstate, gold, other, unknown

    public var id: Self { self }
    public var title: String {
        switch self {
        case .globalEquity: "Ações globais"
        case .brazilFixedIncome: "Renda fixa Brasil"
        case .brazilEquity: "Ações Brasil"
        case .realEstate: "Imobiliário"
        case .gold: "Ouro"
        case .other: "Outros"
        case .unknown: "Exposição a conferir"
        }
    }

    public static func classify(_ position: Position) -> Self {
        let symbol = position.symbol.uppercased()
        if ["WRLD11", "IVVB11", "NASD11", "ACWI11", "SPXI11", "EURP11"].contains(symbol) { return .globalEquity }
        if ["GOLD11", "GLD", "IAU"].contains(symbol) { return .gold }
        if symbol == "DIVO11" { return .brazilEquity }
        if position.brokerage?.isPrivatePension == true { return .unknown }
        let market = position.brokerage?.market.uppercased()
        if position.assetClass == .fixedIncome, market == nil || market == "B3" || market == "BRASIL" {
            return .brazilFixedIncome
        }
        // Listing venue and settlement currency do not establish the strategy of an unknown fund.
        switch position.assetClass {
        case .brazilStocks: return .brazilEquity
        case .realEstate: return .realEstate
        case .fixedIncome, .global, .other: return .unknown
        }
    }
}

public enum FinancialPaymentKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case distribution, coupon, rental, amortization, redemption

    public var id: Self { self }
    public var title: String {
        switch self {
        case .distribution: "Proventos"
        case .coupon: "Cupons"
        case .rental: "Aluguéis"
        case .amortization: "Amortizações"
        case .redemption: "Resgates"
        }
    }
}

public struct PositionPayment: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let ownershipKey: String
    public var first: Date
    public var kind: FinancialPaymentKind
    public var interval: Int
    public var count: Int
    public var grossPerUnit: Decimal?
    public var netPerUnit: Decimal?
    public var integralNominalValue: Decimal?
    public var source: String
    public var reference: Date
    public var useForRetirement: Bool

    public init(id: String, ownershipKey: String, first: Date, kind: FinancialPaymentKind,
                interval: Int, count: Int, grossPerUnit: Decimal? = nil, netPerUnit: Decimal? = nil,
                integralNominalValue: Decimal? = nil, source: String, reference: Date,
                useForRetirement: Bool = true) {
        self.id = id; self.ownershipKey = ownershipKey; self.first = first; self.kind = kind
        self.interval = interval; self.count = count; self.grossPerUnit = grossPerUnit
        self.netPerUnit = netPerUnit; self.integralNominalValue = integralNominalValue
        self.source = source; self.reference = reference; self.useForRetirement = useForRetirement
    }

    public var isValid: Bool {
        let validAmounts = [grossPerUnit, netPerUnit, integralNominalValue].compactMap { $0 }
            .allSatisfy { $0.isFinite && $0 > 0 && $0 <= 1_000_000_000 }
        return (1...240).contains(count) && [1, 6].contains(interval) && validAmounts
            && (grossPerUnit != nil || netPerUnit != nil || integralNominalValue != nil)
            && (!source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && (integralNominalValue == nil || kind == .amortization && [60, 240].contains(count))
            && (netPerUnit.map { net in grossUnit(at: 0).map { net <= $0 } ?? true } ?? true)
    }

    public func grossUnit(at index: Int) -> Decimal? {
        guard let vni = integralNominalValue else { return grossPerUnit }
        guard count > 0, (0..<count).contains(index) else { return nil }
        var rate = Decimal(100) / Decimal(count)
        var truncated = Decimal.zero
        NSDecimalRound(&truncated, &rate, 6, .down)
        let percent = index == count - 1 ? 100 - truncated * Decimal(count - 1) : truncated
        return vni * percent / 100
    }

    public func netUnit(at index: Int) -> Decimal? {
        guard let netPerUnit else { return nil }
        if let first = grossUnit(at: 0), first > 0, let actual = grossUnit(at: index) {
            return netPerUnit * actual / first
        }
        return netPerUnit
    }
}

public struct ReserveAllocation: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let ownershipKey: String
    public var amount: Decimal
    public init(id: String, ownershipKey: String, amount: Decimal) {
        self.id = id; self.ownershipKey = ownershipKey; self.amount = amount
    }
}

public struct RetirementSettings: Codable, Equatable, Sendable {
    public var essentialExpenses: Decimal?
    public var reserveMonths = 6
    public var reserve: [ReserveAllocation] = []
    public var payments: [PositionPayment] = []
    public init() {}

    public var reserveTarget: Decimal? { essentialExpenses.map { $0 * Decimal(reserveMonths) } }
}

public struct FinancialPayment: Identifiable, Sendable {
    public enum Status: Sendable {
        case received, scheduled, estimated, missing
        public var title: String {
            switch self {
            case .received: "Recebido"
            case .scheduled: "Programado"
            case .estimated: "Estimativa"
            case .missing: "A conferir"
            }
        }
    }

    public let id: String
    public let assetID: String?
    public let name: String
    public let date: Date
    public let kind: FinancialPaymentKind
    public let status: Status
    public let gross: Decimal?
    public let net: Decimal?
    public let source: String
    public let reference: Date?
    public var forecastAmount: Decimal? { net ?? gross }
    public var participatesInPlan: Bool = true
    public var owners: [String] = []
}

public struct FinancialCalendar: Sendable {
    public struct Month: Identifiable, Sendable {
        public let date: Date
        public let entries: [FinancialPayment]
        public var id: Date { date }
    }

    public let months: [Month]
    public let next90Days: Decimal?
    public let next90DaysGrossOnly: Decimal?
    public let hasGrossOrUnknown: Bool
}

public enum RetirementIncomeEngine {
    public static func dates(for payment: PositionPayment, from: Date, through: Date) -> [(Int, Date)] {
        guard payment.isValid else { return [] }
        let calendar = JourneyEngine.calendar
        let firstMonth = JourneyEngine.monthStart(payment.first)
        let referenceMonth = JourneyEngine.monthStart(from)
        let months = calendar.dateComponents([.month], from: firstMonth, to: referenceMonth).month ?? 0
        let first = max(0, months / payment.interval)
        guard first < payment.count else { return [] }
        var result: [(Int, Date)] = []
        for index in first..<payment.count {
            guard let date = calendar.date(byAdding: .month, value: index * payment.interval, to: payment.first),
                  date < through else { break }
            if date >= from { result.append((index, date)) }
        }
        return result
    }

    public static func matching(_ payment: PositionPayment, asset: PlanAsset) -> Bool {
        payment.isValid && asset.id == payment.id && asset.ownershipKey == payment.ownershipKey
    }

    public static func reserveAmounts(_ config: RetirementSettings, assets: [PlanAsset],
                                      onlyInPlan: Bool) -> [String: Decimal] {
        let positions = Dictionary(assets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let payments = Set(config.payments.map(\.id))
        let allocations = Dictionary(grouping: config.reserve, by: \.id)
        return allocations.reduce(into: [:]) { result, pair in
            guard pair.value.count == 1, let allocation = pair.value.first, let asset = positions[pair.key],
                  allocation.ownershipKey == asset.ownershipKey, allocation.amount.isFinite,
                  allocation.amount > 0, !payments.contains(asset.id),
                  asset.id.hasPrefix("cash:") || asset.id.hasPrefix("position:")
            else { return }
            let balance = (onlyInPlan ? asset.includedValue : asset.value) ?? 0
            result[pair.key] = min(allocation.amount, max(0, balance))
        }
    }

    public static func calendar(portfolio raw: Portfolio, scope: FamilyScope, dashboard: JourneyDashboard,
                                settings: RetirementSettings) -> FinancialCalendar {
        let calendar = JourneyEngine.calendar
        let now = dashboard.now
        let today = calendar.startOfDay(for: now)
        let start = JourneyEngine.monthStart(today)
        let end = calendar.date(byAdding: .month, value: 12, to: start) ?? start
        let ninety = calendar.date(byAdding: .day, value: 90, to: today) ?? today
        let portfolio = JourneyEngine.scoped(raw, scope)
        let positions = Dictionary(portfolio.positions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let behaviorByID = positions.mapValues(PaymentPattern.detect)
        let properties = Dictionary(portfolio.wealthState.properties.map { ("property:" + $0.id.uuidString, $0) },
                                    uniquingKeysWith: { first, _ in first })
        let people = Dictionary((portfolio.family?.people ?? []).map { ($0.id, $0.name) },
                                uniquingKeysWith: { first, _ in first })
        let visibleOwners = Set(JourneyEngine.ownerIDs(raw, scope: scope) ?? [])
        func names(_ ids: [String]) -> [String] { ids.filter(visibleOwners.contains).compactMap { people[$0] } }
        let capital = capitalReceipts(portfolio, from: start, through: now)
        let capitalIDs = Set(capital.map { "movement:" + $0.id.dropFirst("capital:".count) })
        let actual = dashboard.receipts.compactMap { receipt -> FinancialPayment? in
            guard receipt.received, !receipt.isExpense, receipt.nature == .passive,
                  !capitalIDs.contains(receipt.id),
                  receipt.date >= start, receipt.date <= now else { return nil }
            let kind: FinancialPaymentKind = receipt.isRentalReceipt ? .rental
                : classifyMovement(receipt.detail) ?? .distribution
            return .init(id: receipt.id, assetID: receipt.assetID, name: receipt.name, date: receipt.date,
                         kind: kind, status: .received, gross: nil, net: receipt.amount,
                         source: receipt.detail, reference: receipt.date, owners: names(receipt.ownerIDs))
        } + capital
        let observed = Dictionary(grouping: actual.filter { $0.net != nil }, by: matchKey)
        var output = actual
        func addForecast(_ row: FinancialPayment) {
            guard let matching = observed[matchKey(row)], !matching.isEmpty else { output.append(row); return }
            if row.kind == .rental || row.status == .estimated { return }
            if matching.count == 1, let expected = row.net, let received = matching[0].net,
               abs(expected - received) <= Decimal(string: "0.01")! { return }
            output.append(.init(id: row.id, assetID: row.assetID, name: row.name, date: row.date, kind: row.kind,
                                status: .missing, gross: nil, net: nil,
                                source: "Existe recebimento no mês. Confira a correspondência com a previsão.",
                                reference: row.reference, participatesInPlan: row.participatesInPlan,
                                owners: row.owners))
        }
        var registered = Set<String>()

        for payment in settings.payments {
            guard let position = positions[String(payment.id.dropFirst("position:".count))],
                  payment.ownershipKey == StrategicPlanEngine.ownershipKey(raw, assetID: payment.id),
                  payment.id.hasPrefix("position:"), payment.isValid, position.quantity > 0,
                  position.brokerage?.quantityIsReported != false,
                  registered.insert(payment.id).inserted else { continue }
            for (index, date) in dates(for: payment, from: today, through: end) {
                let row = FinancialPayment(id: payment.id + ":\(index)", assetID: payment.id,
                    name: position.name, date: date, kind: payment.kind, status: .scheduled,
                    gross: payment.grossUnit(at: index).map { $0 * position.quantity },
                    net: payment.netUnit(at: index).map { $0 * position.quantity },
                    source: payment.source, reference: payment.reference, participatesInPlan: payment.useForRetirement,
                    owners: names(JourneyEngine.owners(portfolio, key: payment.id)))
                addForecast(row)
            }
        }

        for position in portfolio.positions {
            let key = "position:" + position.id
            guard !registered.contains(key) else { continue }
            let behavior = behaviorByID[position.id] ?? .unknown
            if behavior.installments != nil || behavior == .coupon {
                let first = PaymentPattern.suggestedConversion(position)
                let last = first.flatMap { date in behavior.installments.flatMap { calendar.date(byAdding: .month, value: $0 - 1, to: date) } }
                if last.map({ $0 >= today }) ?? true {
                    let date = max(today, first ?? today)
                    if date < end {
                        output.append(.init(id: key + ":pending", assetID: key, name: position.name, date: date,
                            kind: behavior == .coupon ? .coupon : .amortization, status: .missing,
                            gross: nil, net: nil, source: "Confirme a série, as parcelas e o valor de referência.", reference: nil))
                    }
                }
            } else if behavior == .maturity, let date = position.maturity, date >= today, date < end {
                output.append(.init(id: key + ":maturity", assetID: key, name: position.name, date: date,
                    kind: .redemption, status: .missing, gross: nil, net: nil,
                    source: "Vencimento do cadastro · valor a confirmar", reference: position.asOf))
            }
        }

        let manuallyScheduled = dashboard.receipts.filter {
            !$0.received && !$0.recurring && !$0.isExpense && $0.nature == .passive
                && $0.date >= today && $0.date < end
        }
        var manualKeys = Set<String>()
        for receipt in manuallyScheduled {
            let row = FinancialPayment(id: receipt.id, assetID: receipt.assetID, name: receipt.name, date: receipt.date,
                kind: receipt.isRentalReceipt ? .rental : .distribution, status: .estimated,
                gross: nil, net: receipt.amount, source: "Previsão cadastrada", reference: nil,
                owners: names(receipt.ownerIDs))
            manualKeys.insert(matchKey(row))
            addForecast(row)
        }
        let estimates = dashboard.passive.assets.compactMap { row -> (String, Position, Decimal, String)? in
            let id = row.id
            guard row.asset.isFinancial, !row.incomeIsPartial, id.hasPrefix("position:"), !registered.contains(id),
                  let position = positions[String(id.dropFirst("position:".count))],
                  behaviorByID[position.id] == .variable, let amount = row.monthlyIncome, amount > 0
            else { return nil }
            return (id, position, amount, row.method)
        }
        for offset in 0..<12 {
            if Task.isCancelled { break }
            guard let month = calendar.date(byAdding: .month, value: offset, to: start) else { continue }
            let assets = Dictionary(grouping: PassiveIncomeEngine.streams(portfolio, at: max(today, month))
                .filter { $0.isRental && !$0.isExpense }, by: \.assetID)
            for (id, streams) in assets {
                guard let id, let property = properties[id] else { continue }
                let day = max(1, min(property.dueDay, calendar.range(of: .day, in: .month, for: month)?.count ?? 28))
                guard let date = calendar.date(byAdding: .day, value: day - 1, to: month), date >= today,
                      property.isRented(on: date) else { continue }
                let row = FinancialPayment(id: id + ":rent:" + String(month.timeIntervalSince1970), assetID: id,
                    name: property.name, date: date, kind: .rental, status: .estimated,
                    gross: streams.reduce(0) { $0 + $1.amount }, net: nil,
                    source: "Aluguel informado", reference: property.asOf)
                if !manualKeys.contains(matchKey(row)) { addForecast(row) }
            }
            for (id, position, amount, method) in estimates {
                let estimate = FinancialPayment(id: id + ":estimate:" + String(month.timeIntervalSince1970),
                    assetID: id, name: position.name, date: max(today, calendar.date(byAdding: .day, value: 27, to: month) ?? month),
                    kind: .distribution, status: .estimated,
                    gross: nil, net: amount, source: method + " · competência mensal", reference: dashboard.passive.annualEnd,
                    owners: names(JourneyEngine.owners(portfolio, key: id)))
                if !manualKeys.contains(matchKey(estimate)) { addForecast(estimate) }
            }
        }
        let grouped = Dictionary(grouping: output, by: { JourneyEngine.monthStart($0.date) })
        let months = (0..<12).compactMap { offset -> FinancialCalendar.Month? in
            guard let date = calendar.date(byAdding: .month, value: offset, to: start) else { return nil }
            return .init(date: date, entries: (grouped[date] ?? []).sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date })
        }
        let upcoming = output.filter { $0.status != .received && $0.date < ninety }
        let values = upcoming.compactMap(\.net)
        let gross = upcoming.filter { $0.net == nil }.compactMap(\.gross)
        return .init(months: months, next90Days: values.isEmpty ? nil : values.reduce(0, +),
                     next90DaysGrossOnly: gross.isEmpty ? nil : gross.reduce(0, +),
                     hasGrossOrUnknown: upcoming.contains { $0.net == nil })
    }

    private static func matchKey(_ payment: FinancialPayment) -> String {
        (payment.assetID ?? payment.id) + ":" + payment.kind.rawValue + ":" + String(JourneyEngine.monthStart(payment.date).timeIntervalSince1970)
    }

    private static func classifyMovement(_ description: String) -> FinancialPaymentKind? {
        let value = B3Importer.normalize(description)
        if value.contains("amortiza") || value.contains("devolucao de capital") { return .amortization }
        if value.contains("resgate") || value.contains("vencimento") { return .redemption }
        if value.contains("cupom") || value.contains("juros semestrais") || value.contains("pagamento de juros") { return .coupon }
        return nil
    }

    private static func capitalReceipts(_ portfolio: Portfolio, from start: Date, through end: Date) -> [FinancialPayment] {
        let keyed = Dictionary(grouping: portfolio.positions, by: { $0.symbol.uppercased() + "|" + B3Importer.normalize($0.institution) })
        return portfolio.movements.compactMap { movement in
            guard movement.kind == .other, movement.date >= start, movement.date <= end,
                  let amount = movement.amount, amount > 0,
                  let kind = classifyMovement(movement.description), kind == .amortization || kind == .redemption,
                  !B3Importer.normalize(movement.description).contains("provision"),
                  !B3Importer.normalize(movement.description).contains("previst") else { return nil }
            let candidates = keyed[movement.symbol.uppercased() + "|" + B3Importer.normalize(movement.institution)] ?? []
            let owners = Set(JourneyEngine.owners(portfolio, key: "movement:" + movement.id))
            let positions = candidates.filter { portfolio.family == nil || !owners.isDisjoint(with: JourneyEngine.owners(portfolio, key: "position:" + $0.id)) }
            return .init(id: "capital:" + movement.id, assetID: positions.count == 1 ? "position:" + positions[0].id : nil,
                         name: movement.symbol, date: movement.date, kind: kind, status: .received,
                         gross: nil, net: amount, source: movement.description + " · " + movement.institution,
                         reference: movement.date)
        }
    }
}

public struct PortfolioIncomeInsights: Sendable {
    public struct Account: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let source: String
        public let count: Int
        public let missing: Int
        public let earliest: Date
        public let latest: Date
    }

    public struct Holding: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let institution: String
    }

    public struct Exposure: Identifiable, Sendable {
        public let id: InvestmentExposure
        public let amount: Decimal
        public let missing: Int
    }

    public struct PaymentReference: Sendable {
        public let received: Decimal
        public let valuation: Decimal
        public let period: DateInterval
        public let isPartial: Bool

        public var annualPercent: Decimal { received / valuation * 100 }
        public func monthlyAmount(for capital: Decimal) -> Decimal { capital * received / valuation / 12 }
    }

    public let accounts: [Account]
    public let exposure: [Exposure]
    public let payments: [PaymentPattern: [Holding]]
    public let firstMovement: Date?
    public let lastMovement: Date?
    public let amountKnown: Decimal
    public let investableExposure: [Exposure]
    public let paymentReferences: [InvestmentExposure: PaymentReference]

    public init(_ portfolio: Portfolio, reserveByPosition: [String: Decimal] = [:], dashboard: JourneyDashboard? = nil) {
        let groups = Dictionary(grouping: portfolio.positions) {
            $0.institution + "|" + ($0.brokerage?.accountKey ?? "") + "|" + ($0.brokerage?.provider.title ?? $0.source)
        }
        accounts = groups.compactMap { key, positions in
            let dates = positions.map(\.valuationDate)
            guard let first = positions.first, let earliest = dates.min(), let latest = dates.max() else { return nil }
            return Account(id: key, name: first.institution, source: first.brokerage?.provider.title ?? first.source,
                           count: positions.count, missing: positions.filter { $0.currentValue == nil }.count,
                           earliest: earliest, latest: latest)
        }.sorted { $0.id < $1.id }
        let classes = Dictionary(grouping: portfolio.positions, by: InvestmentExposure.classify)
        exposure = InvestmentExposure.allCases.compactMap { key in
            guard let positions = classes[key] else { return nil }
            let values = positions.compactMap(\.currentValue)
            return Exposure(id: key, amount: values.reduce(0, +), missing: positions.count - values.count)
        }
        amountKnown = exposure.reduce(0) { $0 + $1.amount }
        let policies = Dictionary(portfolio.journeyState.assets.map { ($0.id, $0.participatesInPlan) },
                                  uniquingKeysWith: { _, recent in recent })
        investableExposure = InvestmentExposure.allCases.compactMap { key in
            guard let group = classes[key] else { return nil }
            let selected = group.filter { policies["position:" + $0.id] != false }
            guard !selected.isEmpty else { return nil }
            let known = selected.compactMap { position in
                position.currentValue.map { max(0, $0 - reserveByPosition["position:" + position.id, default: 0]) }
            }
            return Exposure(id: key, amount: known.reduce(0, +), missing: selected.count - known.count)
        }
        if let dashboard {
            paymentReferences = Self.paymentReferences(classes, policies: policies, dashboard: dashboard)
        } else {
            paymentReferences = [:]
        }
        payments = Dictionary(grouping: portfolio.positions, by: PaymentPattern.detect)
            .mapValues { $0.map { Holding(id: $0.id, name: $0.name, institution: $0.institution) } }
        firstMovement = portfolio.movements.map(\.date).min()
        lastMovement = portfolio.movements.map(\.date).max()
    }

    private static func paymentReferences(_ classes: [InvestmentExposure: [Position]], policies: [String: Bool],
                                          dashboard: JourneyDashboard) -> [InvestmentExposure: PaymentReference] {
        let start = dashboard.income.annualStart
        let end = dashboard.income.annualEnd
        let exclusiveEnd = JourneyEngine.monthStart(dashboard.now)
        var receiptsByPosition: [String: Decimal] = [:]
        for item in dashboard.receipts where item.received && !item.isExpense && item.nature == .passive
            && item.date >= start && item.date < exclusiveEnd {
            guard let assetID = item.assetID, let amount = item.amount, amount.isFinite, amount > 0 else { continue }
            receiptsByPosition[assetID, default: 0] += amount
        }
        var references: [InvestmentExposure: PaymentReference] = [:]
        for (exposure, positions) in classes where exposure != .unknown && exposure != .other {
            let included = positions.filter { policies["position:" + $0.id] != false }
            guard !included.isEmpty, included.allSatisfy({ $0.currentValue.map { $0.isFinite && $0 > 0 } == true }) else { continue }
            let valuation = included.compactMap(\.currentValue).reduce(0, +)
            let received = included.reduce(Decimal.zero) { $0 + receiptsByPosition["position:" + $1.id, default: 0] }
            guard valuation.isFinite, received.isFinite, received > 0, received <= valuation else { continue }
            references[exposure] = .init(received: received, valuation: valuation, period: DateInterval(start: start, end: end),
                                         isPartial: !dashboard.income.trailingComplete)
        }
        return references
    }
}
