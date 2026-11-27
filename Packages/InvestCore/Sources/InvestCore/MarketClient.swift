import Foundation

public struct MarketQuote: Codable, Identifiable, Sendable {
    public var symbol: String
    public var name: String
    public var price: Decimal
    public var changePercent: Decimal?
    public var timestamp: Date
    public var id: String { symbol }
}

public struct MacroIndicator: Codable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var value: Decimal
    public var date: Date
    public var unit: String
    public var sourceURL: URL
}

public enum MarketError: LocalizedError {
    case http(Int), invalidData, futureDate, changedSymbol(String), unauthorized
    public var errorDescription: String? {
        switch self {
        case .http(let code): "O provedor respondeu com erro \(code). Os últimos dados foram preservados."
        case .invalidData: "O provedor enviou dados incompletos ou inválidos."
        case .futureDate: "O provedor retornou uma data futura. O dado foi descartado."
        case .changedSymbol(let symbol): "O código mudou para \(symbol). Revise o ativo e a conversão antes de atualizar."
        case .unauthorized: "Este ativo requer uma chave e um plano compatível da brapi. Configure seu acesso em Ajustes."
        }
    }
}

public struct MarketClient: Sendable {
    public init() {}
    func get(_ url: URL, token: String? = nil, allowEmptySGS: Bool = false) async throws -> Data {
        var request = URLRequest(url: url); request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token, !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw MarketError.invalidData }
        if (response.statusCode == 401 || response.statusCode == 403) && url.host == "brapi.dev" { throw MarketError.unauthorized }
        if allowEmptySGS, url.host == "api.bcb.gov.br", response.statusCode == 404 {
            struct SGSError: Decodable {
                struct Detail: Decodable { let detail: String }
                let erro: Detail
            }
            if let body = try? JSONDecoder().decode(SGSError.self, from: data),
               body.erro.detail.hasSuffix("SGSNegocioException: Value(s) not found") {
                return Data("[]".utf8)
            }
        }
        guard response.statusCode == 200 else { throw MarketError.http(response.statusCode) }
        guard data.count <= 2_000_000 else { throw MarketError.invalidData }
        return data
    }

    public func quote(symbol: String, token: String? = nil, now: Date = Date()) async throws -> MarketQuote {
        if (token ?? "").isEmpty, ["PETR4", "VALE3", "ITUB4", "MGLU3"].contains(symbol) {
            let data = try await get(URL(string: "https://brapi.dev/api/quote/\(symbol)")!)
            return try Self.decodePublicQuote(data, requested: symbol, now: now)
        }
        var components = URLComponents(string: "https://brapi.dev/api/v2/stocks/quote")!
        components.queryItems = [.init(name: "symbols", value: symbol)]
        return try Self.decodeQuote(try await get(components.url!, token: token), requested: symbol, now: now)
    }

    static func decodePublicQuote(_ data: Data, requested: String, now: Date) throws -> MarketQuote {
        struct Envelope: Decodable {
            let results: [QuotePayload]
        }
        guard let item = try JSONDecoder().decode(Envelope.self, from: data).results.first,
              item.symbol == requested else { throw MarketError.invalidData }
        return try validatedQuote(item, symbol: requested, now: now)
    }

    private struct QuotePayload: Decodable {
        var symbol: String?
        var shortName: String?
        var currency: String?
        var regularMarketPrice: Decimal?
        var regularMarketChangePercent: Decimal?
        var regularMarketTime: String?
    }

    public static func decodeQuote(_ data: Data, requested: String, now: Date) throws -> MarketQuote {
        struct Envelope: Decodable {
            struct Item: Decodable {
                var requestedSymbol: String
                var symbol: String
                var changed: Bool
                var data: QuotePayload
            }
            var results: [Item]
        }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard let item = envelope.results.first(where: { $0.requestedSymbol == requested }) else { throw MarketError.invalidData }
        guard !item.changed && item.symbol == requested else { throw MarketError.changedSymbol(item.symbol) }
        return try validatedQuote(item.data, symbol: requested, now: now)
    }

    private static func validatedQuote(_ item: QuotePayload, symbol: String, now: Date) throws -> MarketQuote {
        guard item.currency == "BRL", let price = item.regularMarketPrice, price > 0,
              let string = item.regularMarketTime else { throw MarketError.invalidData }
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let timestamp = formatter.date(from: string) ?? ISO8601DateFormatter().date(from: string) else { throw MarketError.invalidData }
        guard timestamp <= now.addingTimeInterval(300) else { throw MarketError.futureDate }
        return .init(symbol: symbol, name: item.shortName ?? symbol, price: price,
                     changePercent: item.regularMarketChangePercent, timestamp: timestamp)
    }

    public func macro(series: Int, name: String, unit: String, now: Date = Date()) async throws -> MacroIndicator {
        let url = Self.sgsURL(series: series, now: now)
        let points = try Self.decodeSGS(try await get(url), now: now)
        guard let point = points.last else { throw MarketError.invalidData }
        return .init(id: String(series), name: name, value: point.value, date: point.date, unit: unit, sourceURL: url)
    }
}
