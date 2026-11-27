import Foundation

public struct FundamentalMetric: Identifiable, Sendable {
    public enum Unit: Sendable { case multiple, percent, money, number }
    public var id: String
    public var title: String
    public var value: Decimal?
    public var unit: Unit
    public var explanation: String
    public var formatted: String {
        guard let value else { return "Não informado" }
        switch unit {
        case .multiple: return FinancialFormat.number(value) + "×"
        case .percent: return FinancialFormat.number(value) + "%"
        case .money: return FinancialFormat.money(value)
        case .number: return FinancialFormat.number(value)
        }
    }
}

public struct Fundamentals: Sendable {
    public var symbol: String
    public var referenceDate: Date?
    public var fetchedAt: Date
    public var metrics: [FundamentalMetric]
    public var sourceURL: URL
    public var isRealEstate: Bool
}

extension MarketClient {
    public func fundamentals(symbol: String, realEstate: Bool, token: String? = nil, now: Date = Date()) async throws -> Fundamentals {
        var components = URLComponents(string: realEstate ? "https://brapi.dev/api/v2/fii/indicators" : "https://brapi.dev/api/v2/stocks/statistics")!
        components.queryItems = [.init(name: "symbols", value: symbol)]
        if !realEstate { components.queryItems?.append(.init(name: "mode", value: "current")) }
        let data = try await get(components.url!, token: token)
        return try Self.decodeFundamentals(data, symbol: symbol, realEstate: realEstate, now: now, sourceURL: components.url!)
    }
    public static func decodeFundamentals(_ data: Data, symbol: String, realEstate: Bool, now: Date, sourceURL: URL) throws -> Fundamentals {
        var metrics: [FundamentalMetric] = []
        var reference: Date?
        if realEstate {
            struct Envelope: Decodable {
                struct Item: Decodable {
                    var symbol: String; var asOfDate: String?
                    var priceToNav: Decimal?; var dividendYield12m: Decimal?
                    var navPerShare: Decimal?; var equity: Decimal?; var totalInvestors: Decimal?
                }
                var fiis: [Item]
            }
            let envelope = try JSONDecoder().decode(Envelope.self, from: data)
            guard let item = envelope.fiis.first(where: { $0.symbol == symbol }) else { throw MarketError.invalidData }
            if let text = item.asOfDate { reference = B3Importer.parseDate(String(text.prefix(10))) }
            metrics = [
                .init(id: "pvp", title: "P/VP", value: item.priceToNav, unit: .multiple, explanation: "Preço dividido pelo valor patrimonial por cota na referência do provedor."),
                .init(id: "dy", title: "Dividend yield · 12m", value: item.dividendYield12m.map { $0 * 100 }, unit: .percent, explanation: "Rendimentos dos últimos 12 meses em relação ao preço de referência. Não é rendimento futuro garantido."),
                .init(id: "nav", title: "Valor patrimonial/cota", value: item.navPerShare, unit: .money, explanation: "Patrimônio líquido dividido pelo número de cotas."),
                .init(id: "equity", title: "Patrimônio líquido", value: item.equity, unit: .money, explanation: "Patrimônio líquido informado para o fundo."),
                .init(id: "investors", title: "Cotistas", value: item.totalInvestors, unit: .number, explanation: "Número de investidores da referência publicada.")
            ]
        } else {
            struct Envelope: Decodable {
                struct Item: Decodable {
                    struct Values: Decodable {
                        var trailingPE: Decimal?; var priceToBook: Decimal?; var dividendYield: Decimal?
                        var enterpriseToEbitda: Decimal?; var profitMargins: Decimal?; var beta: Decimal?
                        var mostRecentQuarter: String?
                    }
                    var requestedSymbol: String; var symbol: String; var changed: Bool; var data: Values
                }
                var results: [Item]
            }
            let envelope = try JSONDecoder().decode(Envelope.self, from: data)
            guard let item = envelope.results.first(where: { $0.requestedSymbol == symbol }) else { throw MarketError.invalidData }
            guard !item.changed && item.symbol == symbol else { throw MarketError.changedSymbol(item.symbol) }
            if let text = item.data.mostRecentQuarter { reference = B3Importer.parseDate(String(text.prefix(10))) }
            metrics = [
                .init(id: "pe", title: "P/L", value: item.data.trailingPE, unit: .multiple, explanation: "Preço em relação ao lucro por ação dos últimos 12 meses. Um múltiplo isolado não define se o ativo está barato."),
                .init(id: "pvp", title: "P/VP", value: item.data.priceToBook, unit: .multiple, explanation: "Preço dividido pelo valor patrimonial por ação."),
                .init(id: "dy", title: "Dividend yield", value: item.data.dividendYield.map { $0 * 100 }, unit: .percent, explanation: "Proventos em relação ao preço na metodologia do provedor. O passado não determina pagamentos futuros."),
                .init(id: "evebitda", title: "EV/EBITDA", value: item.data.enterpriseToEbitda, unit: .multiple, explanation: "Valor da firma em relação ao EBITDA. A comparação depende do setor e do período."),
                .init(id: "margin", title: "Margem líquida", value: item.data.profitMargins.map { $0 * 100 }, unit: .percent, explanation: "Lucro líquido em relação à receita, na referência financeira do provedor."),
                .init(id: "beta", title: "Beta", value: item.data.beta, unit: .multiple, explanation: "Sensibilidade histórica ao mercado conforme a metodologia do provedor.")
            ]
        }
        if let reference, Self.brazilCalendar.startOfDay(for: reference) > Self.brazilCalendar.startOfDay(for: now) { throw MarketError.futureDate }
        guard metrics.contains(where: { $0.value != nil }) else { throw MarketError.invalidData }
        return .init(symbol: symbol, referenceDate: reference, fetchedAt: now, metrics: metrics, sourceURL: sourceURL, isRealEstate: realEstate)
    }
}
