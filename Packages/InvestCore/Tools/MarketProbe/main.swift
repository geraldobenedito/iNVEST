import Foundation
import InvestCore
import Darwin

struct ProbeReport: Encodable {
    struct FundamentalResult: Encodable {
        var symbol: String
        var referenceDate: Date?
        var fetchedAt: Date
        var sourceURL: URL
        var metrics: [String: Decimal]
    }
    var checkedAt = Date()
    var indicators: [IndicatorSeries] = []
    var fundamentals: [FundamentalResult] = []
    var errors: [String] = []
}

@main struct MarketProbe {
    static func main() async throws {
        let client = MarketClient()
        var report = ProbeReport()
        for id in IndicatorID.allCases where id.series != nil {
            do { report.indicators.append(try await client.indicator(id)) }
            catch { report.errors.append("\(id.title): \(error.localizedDescription)") }
        }
        do {
            let currencies = try await client.currencyIndicators()
            for var series in currencies {
                do {
                    let history = try await client.currencyHistory(series.id)
                    var points = Dictionary(uniqueKeysWithValues: history.map { ($0.date, $0.value) })
                    for point in series.points { points[point.date] = point.value }
                    series.points = points.map { .init(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
                } catch { report.errors.append("\(series.indicator.title) history: \(error.localizedDescription)") }
                report.indicators.append(series)
            }
        }
        catch { report.errors.append("Currencies: \(error.localizedDescription)") }
        for item in [("PETR4", false), ("HGLG11", true)] {
            do {
                let result = try await client.fundamentals(symbol: item.0, realEstate: item.1)
                let metrics = Dictionary(uniqueKeysWithValues: result.metrics.compactMap { metric -> (String, Decimal)? in
                    guard let value = metric.value else { return nil }; return (metric.id, value)
                })
                report.fundamentals.append(.init(symbol: result.symbol, referenceDate: result.referenceDate,
                                                 fetchedAt: result.fetchedAt, sourceURL: result.sourceURL, metrics: metrics))
            } catch { report.errors.append("\(item.0): \(error.localizedDescription)") }
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let path = CommandLine.arguments.dropFirst().first ?? "/tmp/invest-live-indicators.json"
        try encoder.encode(report).write(to: URL(fileURLWithPath: path), options: .atomic)
        for series in report.indicators {
            print(series.indicator.title, series.latest.map { series.formatted($0.value) } ?? "missing", "points:", series.points.count,
                  "reference:", series.latest?.date.formatted(date: .numeric, time: .shortened) ?? "missing")
        }
        for result in report.fundamentals { print(result.symbol, "validated metrics:", result.metrics.count) }
        for error in report.errors { print("ERROR:", error) }
        print("Evidence:", path)
        if !report.errors.isEmpty || report.indicators.count != 7 || report.fundamentals.count != 2 { exit(1) }
    }
}
