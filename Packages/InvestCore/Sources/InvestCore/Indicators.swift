import Foundation

public enum IndicatorID: String, CaseIterable, Codable, Identifiable, Sendable {
    case selic, cdi, ipca12, ipcaMonthly, usd, eur, bitcoin
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .selic: "Selic meta"
        case .cdi: "CDI"
        case .ipca12: "IPCA 12 meses"
        case .ipcaMonthly: "IPCA mensal"
        case .usd: "Dólar"
        case .eur: "Euro"
        case .bitcoin: "Bitcoin"
        }
    }
    public var symbol: String {
        switch self { case .usd: "USD/BRL"; case .eur: "EUR/BRL"; case .bitcoin: "BTC/BRL"; default: "BRASIL" }
    }
    public var unit: String {
        switch self { case .selic, .cdi: "% a.a."; case .ipca12: "% em 12 meses"; case .ipcaMonthly: "% no mês"; default: "BRL" }
    }
    public var source: String { series == nil ? "AwesomeAPI" : "Banco Central" }
    public var series: Int? {
        switch self { case .selic: 432; case .cdi: 4389; case .ipca12: 13522; case .ipcaMonthly: 433; default: nil }
    }
    public var currencyCode: String? {
        switch self { case .usd: "USD"; case .eur: "EUR"; case .bitcoin: "BTC"; default: nil }
    }
    public var icon: String {
        switch self { case .selic: "building.columns"; case .cdi: "percent"; case .ipca12, .ipcaMonthly: "basket"; case .usd: "dollarsign"; case .eur: "eurosign"; case .bitcoin: "bitcoinsign" }
    }
    public var isMonthly: Bool { self == .ipca12 || self == .ipcaMonthly }
    public var explanation: String {
        switch self {
        case .selic: "Meta da taxa básica de juros definida pelo Copom. Uma referência para o custo do dinheiro e para investimentos em renda fixa. A unidade é percentual ao ano."
        case .cdi: "Taxa DI expressa em termos anuais, com base em 252 dias úteis. É uma referência de comparação de investimentos; o valor exibido não é a taxa diária."
        case .ipca12: "Inflação acumulada nos 12 meses encerrados no mês de referência. É uma série oficial própria; o aplicativo não soma percentuais mensais para estimá-la."
        case .ipcaMonthly: "Variação do Índice Nacional de Preços ao Consumidor Amplo no mês de referência. O índice é mensal e divulgado posteriormente; não existe um IPCA intradiário."
        case .usd: "Cotação de compra (bid) do dólar em reais informada pelo provedor. Não representa o custo final de uma operação de câmbio, que pode incluir spread e tributos."
        case .eur: "Cotação de compra (bid) do euro em reais informada pelo provedor. A taxa exibida é uma referência de mercado e pode ter atraso."
        case .bitcoin: "Cotação de compra (bid) de Bitcoin em reais informada pelo provedor. O mercado funciona continuamente, mas a consulta e a publicação podem ter atraso."
        }
    }
}

public struct IndicatorPoint: Codable, Equatable, Identifiable, Sendable {
    public var date: Date
    public var value: Decimal
    public var id: Date { date }
    public init(date: Date, value: Decimal) { self.date = date; self.value = value }
}

public struct IndicatorSeries: Codable, Identifiable, Sendable {
    public var indicator: IndicatorID
    public var points: [IndicatorPoint]
    public var fetchedAt: Date
    public var sourceURL: URL
    public var changePercent: Decimal?
    public var id: IndicatorID { indicator }
    public var latest: IndicatorPoint? { points.max { $0.date < $1.date } }
    public init(indicator: IndicatorID, points: [IndicatorPoint], fetchedAt: Date, sourceURL: URL, changePercent: Decimal? = nil) {
        self.indicator = indicator; self.points = points; self.fetchedAt = fetchedAt
        self.sourceURL = sourceURL; self.changePercent = changePercent
    }
    public func isStale(at now: Date = Date()) -> Bool {
        guard let latest else { return true }
        let limit: TimeInterval = indicator.isMonthly ? 75 * 86_400 : indicator.series != nil ? 5 * 86_400 : 2 * 86_400
        return now.timeIntervalSince(latest.date) > limit
    }
    public func formatted(_ value: Decimal) -> String {
        if indicator.series == nil {
            return value.formatted(.currency(code: "BRL").locale(FinancialFormat.brazil).precision(.fractionLength(indicator == .bitcoin ? 2 : 4)))
        }
        return FinancialFormat.number(value) + "%"
    }
}

public struct MarketCache: Codable, Sendable {
    public var version = 1
    public var indicators: [IndicatorSeries]
    public init(indicators: [IndicatorSeries]) { self.indicators = indicators }
    public func validated(at now: Date) -> [IndicatorSeries] {
        var seen: Set<IndicatorID> = []
        return indicators.compactMap { series in
            guard seen.insert(series.id).inserted, series.fetchedAt <= now.addingTimeInterval(300),
                  series.sourceURL.scheme == "https", ["api.bcb.gov.br", "economia.awesomeapi.com.br"].contains(series.sourceURL.host ?? ""),
                  !series.points.isEmpty, series.points.count <= 1000,
                  series.points.allSatisfy({ $0.date <= now.addingTimeInterval(300) && $0.date > Date(timeIntervalSince1970: 0) && abs($0.value) < 1_000_000_000 }) else { return nil }
            var normalized = series
            var byDate: [Date: Decimal] = [:]
            for point in series.points { byDate[point.date] = point.value }
            normalized.points = byDate.map { .init(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
            return normalized
        }
    }
}

extension MarketClient {
    public static var brazilCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return calendar
    }
    public static func sgsURL(series: Int, now: Date, days: Int = 370) -> URL {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = brazilCalendar.timeZone; formatter.dateFormat = "dd/MM/yyyy"
        var url = URLComponents(string: "https://api.bcb.gov.br/dados/serie/bcdata.sgs.\(series)/dados")!
        url.queryItems = [.init(name: "formato", value: "json"),
                          .init(name: "dataInicial", value: formatter.string(from: brazilCalendar.date(byAdding: .day, value: -days, to: now)!)),
                          .init(name: "dataFinal", value: formatter.string(from: now))]
        return url.url!
    }
    public static func decodeSGS(_ data: Data, now: Date, allowEmpty: Bool = false) throws -> [IndicatorPoint] {
        struct Item: Decodable { var data: String; var valor: String }
        let items = try JSONDecoder().decode([Item].self, from: data)
        guard items.count <= 4000 else { throw MarketError.invalidData }
        if allowEmpty && items.isEmpty { return [] }
        var points: [Date: Decimal] = [:]
        for item in items {
            guard let date = B3Importer.parseDate(item.data), let value = FinancialFormat.parse(item.valor),
                  date > Date(timeIntervalSince1970: 0), abs(value) < 100_000 else { continue }
            guard brazilCalendar.startOfDay(for: date) <= brazilCalendar.startOfDay(for: now) else { continue }
            points[date] = value
        }
        guard !points.isEmpty else { throw MarketError.invalidData }
        return points.map { .init(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
    }
    public func indicator(_ id: IndicatorID, now: Date = Date()) async throws -> IndicatorSeries {
        guard let series = id.series else { throw MarketError.invalidData }
        let url = Self.sgsURL(series: series, now: now)
        let points = try Self.decodeSGS(try await get(url), now: now).filter { id.isMonthly || $0.value >= 0 }
        guard !points.isEmpty else { throw MarketError.invalidData }
        return .init(indicator: id, points: points, fetchedAt: now, sourceURL: url)
    }
    public func currencyIndicators(now: Date = Date()) async throws -> [IndicatorSeries] {
        let url = URL(string: "https://economia.awesomeapi.com.br/json/last/USD-BRL,EUR-BRL,BTC-BRL")!
        return try Self.decodeCurrencies(try await get(url), now: now, sourceURL: url)
    }
    public static func decodeCurrencies(_ data: Data, now: Date, sourceURL: URL) throws -> [IndicatorSeries] {
        struct Item: Decodable {
            var code: String; var codein: String; var bid: String
            var pctChange: String?; var timestamp: String
        }
        let items = try JSONDecoder().decode([String: Item].self, from: data)
        let result = [IndicatorID.usd, .eur, .bitcoin].compactMap { id -> IndicatorSeries? in
            guard let code = id.currencyCode, let item = items[code + "BRL"], item.code == code, item.codein == "BRL",
                  let value = FinancialFormat.parse(item.bid), value > 0, value < 1_000_000_000,
                  let epoch = Double(item.timestamp) else { return nil }
            let date = Date(timeIntervalSince1970: epoch > 1_000_000_000_000 ? epoch / 1000 : epoch)
            guard date <= now.addingTimeInterval(300), date > Date(timeIntervalSince1970: 0) else { return nil }
            return .init(indicator: id, points: [.init(date: date, value: value)], fetchedAt: now, sourceURL: sourceURL,
                         changePercent: item.pctChange.flatMap(FinancialFormat.parse))
        }
        guard !result.isEmpty else { throw MarketError.invalidData }
        return result
    }
    public func currencyHistory(_ id: IndicatorID, now: Date = Date()) async throws -> [IndicatorPoint] {
        guard let code = id.currencyCode else { throw MarketError.invalidData }
        let url = URL(string: "https://economia.awesomeapi.com.br/json/daily/\(code)-BRL/60")!
        struct Item: Decodable { var bid: String; var timestamp: String }
        let items = try JSONDecoder().decode([Item].self, from: try await get(url))
        var points: [Date: Decimal] = [:]
        for item in items {
            guard let value = FinancialFormat.parse(item.bid), value > 0, value < 1_000_000_000, let epoch = Double(item.timestamp) else { continue }
            let date = Date(timeIntervalSince1970: epoch > 1_000_000_000_000 ? epoch / 1000 : epoch)
            if date <= now.addingTimeInterval(300), date > Date(timeIntervalSince1970: 0) { points[date] = value }
        }
        guard !points.isEmpty else { throw MarketError.invalidData }
        return points.map { .init(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
    }
}
