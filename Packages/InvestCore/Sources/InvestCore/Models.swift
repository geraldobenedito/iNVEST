import Foundation

public enum AssetClass: String, Codable, CaseIterable, Identifiable, Sendable {
    case fixedIncome, realEstate, brazilStocks, global, other
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fixedIncome: "Renda fixa"
        case .realEstate: "Imobiliário"
        case .brazilStocks: "Ações Brasil"
        case .global: "Global e ouro"
        case .other: "Outros"
        }
    }
    public var icon: String {
        switch self {
        case .fixedIncome: "building.columns"
        case .realEstate: "building.2"
        case .brazilStocks: "chart.line.uptrend.xyaxis"
        case .global: "globe.americas"
        case .other: "square.grid.2x2"
        }
    }
}

public struct PositionQuote: Codable, Equatable, Sendable {
    public let unitPrice: Decimal
    public let date: Date
}

public struct Position: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var symbol: String
    public var name: String
    public var institution: String
    public var issuer: String
    public var assetClass: AssetClass
    public var quantity: Decimal
    public var marketValue: Decimal?
    public var costBasis: Decimal?
    public var asOf: Date
    public var maturity: Date?
    public var source: String
    public var quotedAt: Date?
    public var appliedQuote: PositionQuote?
    public var importIdentity: String?
    public var loanedQuantity: Decimal?
    public var brokerage:BrokerHolding?

    public init(id: String = UUID().uuidString, symbol: String, name: String, institution: String = "Manual",
                issuer: String = "", assetClass: AssetClass, quantity: Decimal, marketValue: Decimal?,
                costBasis: Decimal? = nil, asOf: Date = Date(), maturity: Date? = nil,
                source: String = "Cadastro manual", quotedAt: Date? = nil, importIdentity: String? = nil,
                loanedQuantity: Decimal? = nil) {
        self.id = id; self.symbol = symbol; self.name = name; self.institution = institution
        self.issuer = issuer; self.assetClass = assetClass; self.quantity = quantity
        self.marketValue = marketValue; self.costBasis = costBasis; self.asOf = asOf
        self.maturity = maturity; self.source = source; self.quotedAt = quotedAt
        self.importIdentity = importIdentity; self.loanedQuantity = loanedQuantity
    }
    public var supportsMarketValuation: Bool {
        guard isListed, quantity > 0, maturity == nil, assetClass != .fixedIncome else { return false }
        guard let brokerage else { return true }
        return brokerage.market == "B3" && brokerage.valueCurrency == "BRL" && brokerage.quantityIsReported
    }

    public var currentValue: Decimal? {
        guard supportsMarketValuation, let quote = appliedQuote, quote.unitPrice > 0 else { return marketValue }
        return quote.unitPrice * quantity
    }

    public var valuationDate: Date { appliedQuote?.date ?? asOf }

    @discardableResult public mutating func applyMarketQuote(_ quote: MarketQuote, now: Date = Date()) -> Bool {
        let calendar = MarketClient.brazilCalendar
        guard supportsMarketValuation, quote.symbol == symbol, quote.price > 0,
              quote.timestamp <= now.addingTimeInterval(300),
              quote.timestamp >= calendar.date(byAdding: .day, value: -7, to: now)!,
              quote.timestamp >= calendar.startOfDay(for: asOf),
              appliedQuote.map({ quote.timestamp > $0.date }) ?? true else { return false }
        appliedQuote = PositionQuote(unitPrice: quote.price, date: quote.timestamp)
        return true
    }

    mutating func retainNewerQuote(from other: Position?) {
        guard supportsMarketValuation, let other, other.symbol == symbol,
              let quote = other.appliedQuote,
              quote.date >= MarketClient.brazilCalendar.startOfDay(for: asOf),
              appliedQuote.map({ quote.date > $0.date }) ?? true else { return }
        appliedQuote = quote
    }

    public var gain: Decimal? {
        guard let marketValue = currentValue, let costBasis else { return nil }
        return marketValue - costBasis
    }
    public var unitPrice: Decimal? {
        guard brokerage?.quantityIsReported != false, quantity > 0, let marketValue else { return nil }
        return marketValue / quantity
    }
    public var isListed: Bool { symbol.range(of: "^[A-Z][A-Z0-9]{3}[0-9]{1,2}$", options: .regularExpression) != nil }
}

public enum MovementKind: String, Codable, CaseIterable, Sendable {
    case buy, sell, income, transfer, other
    public var title: String {
        switch self {
        case .buy: "Compra"
        case .sell: "Venda"
        case .income: "Provento"
        case .transfer: "Transferência"
        case .other: "Outro evento"
        }
    }
}

public struct Movement: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var date: Date
    public var symbol: String
    public var institution: String
    public var kind: MovementKind
    public var description: String
    public var quantity: Decimal
    public var amount: Decimal?
    public var legacyImportID: String?
    public init(id: String = UUID().uuidString, date: Date, symbol: String, institution: String,
                kind: MovementKind, description: String, quantity: Decimal, amount: Decimal?, legacyImportID: String? = nil) {
        self.id = id; self.date = date; self.symbol = symbol; self.institution = institution
        self.kind = kind; self.description = description; self.quantity = quantity; self.amount = amount
        self.legacyImportID = legacyImportID
    }
}

public enum PlanStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case planned, submitted, confirmed, cancelled
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .planned: "Planejada"
        case .submitted: "Enviada à corretora"
        case .confirmed: "Confirmada"
        case .cancelled: "Cancelada"
        }
    }
}

public struct PlannedOrder: Codable, Identifiable, Sendable {
    public var id: UUID
    public var symbol: String
    public var kind: MovementKind
    public var quantity: Decimal
    public var limitPrice: Decimal?
    public var createdAt: Date
    public var status: PlanStatus
    public var note: String
    public init(symbol: String, kind: MovementKind, quantity: Decimal, limitPrice: Decimal? = nil, note: String = "") {
        self.id = UUID(); self.symbol = symbol; self.kind = kind; self.quantity = quantity
        self.limitPrice = limitPrice; self.createdAt = Date(); self.status = .planned; self.note = note
    }
}

public struct AllocationTarget: Codable, Equatable, Sendable {
    public var assetClass: AssetClass
    public var percent: Decimal
    public init(_ assetClass: AssetClass, _ percent: Decimal) { self.assetClass = assetClass; self.percent = percent }
    public static let balanced: [AllocationTarget] = [.init(.fixedIncome, 25), .init(.realEstate, 25),
                                                    .init(.brazilStocks, 25), .init(.global, 25)]
}

public struct ValuationSnapshot: Codable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var date: Date
    public var total: Decimal
    public var source: String
    public var isPartial: Bool?
    public init(date: Date, total: Decimal, source: String, isPartial: Bool? = nil) {
        self.date = date; self.total = total; self.source = source; self.isPartial = isPartial
    }
}

public struct ImportRecord: Codable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var importedAt: Date
    public var asOf: Date
    public var positions: Int
    public var movements: Int
    public var parserVersion: Int?
    public var wealthMilestone: ImportWealthMilestone?
    public init(id: String, name: String, asOf: Date, positions: Int, movements: Int, parserVersion: Int? = nil) {
        self.id = id; self.name = name; self.importedAt = Date(); self.asOf = asOf
        self.positions = positions; self.movements = movements
        self.parserVersion = parserVersion
    }
}

public struct Portfolio: Codable, Sendable {
    public var schemaVersion = 5
    public var family: FamilyMetadata?
    public var journey:JourneyState?
    public var familyBatches: [FamilyBatch]?
    public var familyCash:[FamilyCash]?
    public var wealth: WealthState?
    public var positions: [Position] = []
    public var movements: [Movement] = []
    public var orders: [PlannedOrder] = []
    public var targets: [AllocationTarget] = AllocationTarget.balanced
    public var history: [ValuationSnapshot] = []
    public var imports: [ImportRecord] = []
    public var watchlist: [String] = []
    public var availableCash: Decimal?
    public var cashConfirmedAt: Date?
    public var legacyMigrated = false
    public init() {}
    public var total: Decimal { positions.compactMap(\.currentValue).reduce(0, +) }
    public var unpricedCount: Int { positions.filter { $0.currentValue == nil }.count }
    public var totalCost: Decimal? {
        guard !positions.isEmpty, positions.allSatisfy({ $0.costBasis != nil }) else { return nil }
        return positions.compactMap(\.costBasis).reduce(0, +)
    }
    public var unrealizedGain: Decimal? {
        guard unpricedCount == 0, let totalCost else { return nil }
        return total - totalCost
    }
    public var lastPositionDate: Date? { positions.map(\.asOf).min() }
    public func value(in assetClass: AssetClass) -> Decimal {
        positions.filter { $0.assetClass == assetClass }.compactMap(\.currentValue).reduce(0, +)
    }
}

public enum FinancialFormat {
    public static let brazil = Locale(identifier: "pt_BR")
    public static func money(_ value: Decimal) -> String {
        value.formatted(.currency(code: "BRL").locale(brazil))
    }
    public static func number(_ value: Decimal, digits: Int = 2) -> String {
        value.formatted(.number.locale(brazil).precision(.fractionLength(0...digits)))
    }
    public static func double(_ value: Decimal) -> Double { NSDecimalNumber(decimal: value).doubleValue }
    public static func editable(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).stringValue.replacingOccurrences(of: ".", with: ",")
    }
    public static func parse(_ text: String) -> Decimal? {
        var clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "R$", with: "").replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: "").replacingOccurrences(of: " ", with: "")
        guard !clean.isEmpty, clean != "-" else { return nil }
        if clean.contains(",") { clean = clean.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        guard clean.range(of: "^-?[0-9]+(\\.[0-9]+)?$", options: .regularExpression) != nil else { return nil }
        return Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX"))
    }
}
