import XCTest
@testable import InvestCore

final class IndicatorTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-11-24T20:00:00Z")!
    let url = URL(string: "https://economia.awesomeapi.com.br/json/last/USD-BRL")!

    func testSGSSelectsNewestDateRegardlessOfResponseOrder() throws {
        let data = Data("""
        [{"data":"23/11/2026","valor":"13.65"},{"data":"20/11/2026","valor":"13.60"},{"data":"24/11/2026","valor":"13.70"}]
        """.utf8)
        let points = try MarketClient.decodeSGS(data, now: now)
        XCTAssertEqual(points.last?.value, Decimal(string: "13.70"))
        XCTAssertEqual(points.count, 3)
    }
    func testFutureObservationIsExcludedWithoutLosingValidHistory() throws {
        let data = Data("""
        [{"data":"09/12/2026","valor":"15"},{"data":"24/11/2026","valor":"13.75"},{"data":"23/11/2026","valor":"13.75"}]
        """.utf8)
        let points = try MarketClient.decodeSGS(data, now: now)
        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(points.last?.date, B3Importer.parseDate("24/11/2026"))
    }
    func testInvalidAndDuplicateRowsDoNotBecomeZero() throws {
        let data = Data("""
        [{"data":"23/11/2026","valor":"-0.32"},{"data":"23/11/2026","valor":"-0.31"},{"data":"24/11/2026","valor":"invalido"}]
        """.utf8)
        let points = try MarketClient.decodeSGS(data, now: now)
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points.last?.value, Decimal(string: "-0.31"))
        XCTAssertThrowsError(try MarketClient.decodeSGS(Data("[]".utf8), now: now))
        XCTAssertThrowsError(try MarketClient.decodeSGS(Data("[{\"data\":\"25/11/2026\",\"valor\":\"1\"}]".utf8), now: now))
    }
    func testSGSQueryEndsAtBrazilianTodayAndHasBoundedPeriod() {
        let components = URLComponents(url: MarketClient.sgsURL(series: 432, now: now), resolvingAgainstBaseURL: false)!
        XCTAssertEqual(components.queryItems?.first { $0.name == "dataFinal" }?.value, "24/11/2026")
        XCTAssertNotNil(components.queryItems?.first { $0.name == "dataInicial" })
        XCTAssertFalse(components.path.contains("ultimos"))
    }
    func testCurrencyContractValidatesPairTimeAndPrice() throws {
        let epoch = Int(now.timeIntervalSince1970 - 60)
        let data = Data("""
        {"USDBRL":{"code":"USD","codein":"BRL","bid":"5.9090","pctChange":"-0.35","timestamp":"\(epoch)"},
         "EURBRL":{"code":"EUR","codein":"USD","bid":"6.4","timestamp":"\(epoch)"},
         "BTCBRL":{"code":"BTC","codein":"BRL","bid":"0","timestamp":"\(epoch)"}}
        """.utf8)
        let values = try MarketClient.decodeCurrencies(data, now: now, sourceURL: url)
        XCTAssertEqual(values.count, 1)
        XCTAssertEqual(values.first?.latest?.value, Decimal(string: "5.909"))
        XCTAssertEqual(values.first?.changePercent, Decimal(string: "-0.35"))
    }
    func testFutureCurrencyCannotAppearAsCurrent() {
        let data = Data("{\"USDBRL\":{\"code\":\"USD\",\"codein\":\"BRL\",\"bid\":\"5.9\",\"timestamp\":\"\(Int(now.timeIntervalSince1970 + 86400))\"}}".utf8)
        XCTAssertThrowsError(try MarketClient.decodeCurrencies(data, now: now, sourceURL: url))
    }
    func testMillisecondCurrencyTimestampIsNormalized() throws {
        let epoch = Int(now.timeIntervalSince1970 * 1000)
        let data = Data("{\"USDBRL\":{\"code\":\"USD\",\"codein\":\"BRL\",\"bid\":\"5.9\",\"timestamp\":\"\(epoch)\"}}".utf8)
        XCTAssertEqual(try MarketClient.decodeCurrencies(data, now: now, sourceURL: url).first?.latest?.date, now)
    }
    func testPublicationCadenceDistinguishesMonthlyInflationAndIntradayFX() {
        let reference = B3Importer.parseDate("01/10/2026")!
        let inflation = IndicatorSeries(indicator: .ipca12, points: [.init(date: reference, value: 4)], fetchedAt: now, sourceURL: url)
        let fx = IndicatorSeries(indicator: .usd, points: [.init(date: reference, value: 5)], fetchedAt: now, sourceURL: url)
        XCTAssertFalse(inflation.isStale(at: now))
        XCTAssertTrue(fx.isStale(at: now))
    }
    func testStockFundamentalsConvertRatiosOnceAndKeepUnknownValuesMissing() throws {
        let data = Data("""
        {"results":[{"requestedSymbol":"PETR4","symbol":"PETR4","changed":false,"data":{"trailingPE":3.79,"priceToBook":1.05,"dividendYield":0.0899,"profitMargins":0.2384,"mostRecentQuarter":"2026-09-30"}}]}
        """.utf8)
        let result = try MarketClient.decodeFundamentals(data, symbol: "PETR4", realEstate: false, now: now, sourceURL: url)
        XCTAssertEqual(result.metrics.first { $0.id == "dy" }?.value, Decimal(string: "8.99"))
        XCTAssertEqual(result.metrics.first { $0.id == "margin" }?.value, Decimal(string: "23.84"))
        XCTAssertNil(result.metrics.first { $0.id == "beta" }?.value)
        XCTAssertEqual(result.metrics.first { $0.id == "pe" }?.formatted, "3,79×")
    }
    func testFIIFundamentalsUseTheirOwnSchemaAndReferenceDate() throws {
        let data = Data("""
        {"fiis":[{"symbol":"HGLG11","asOfDate":"2026-10-01 00:00:00+00","priceToNav":0.8525,"dividendYield12m":0.0958,"navPerShare":165.02}]}
        """.utf8)
        let result = try MarketClient.decodeFundamentals(data, symbol: "HGLG11", realEstate: true, now: now, sourceURL: url)
        XCTAssertEqual(result.referenceDate, B3Importer.parseDate("01/10/2026"))
        XCTAssertEqual(result.metrics.first { $0.id == "dy" }?.value, Decimal(string: "9.58"))
        XCTAssertEqual(result.metrics.first { $0.id == "pvp" }?.value, Decimal(string: "0.8525"))
    }
    func testRenamedOrFutureFundamentalsAreRejected() {
        for data in [
            "{\"results\":[{\"requestedSymbol\":\"OLD3\",\"symbol\":\"NEW3\",\"changed\":true,\"data\":{\"trailingPE\":1}}]}",
            "{\"results\":[{\"requestedSymbol\":\"OLD3\",\"symbol\":\"OLD3\",\"changed\":false,\"data\":{\"trailingPE\":1,\"mostRecentQuarter\":\"2027-01-01\"}}]}"
        ] { XCTAssertThrowsError(try MarketClient.decodeFundamentals(Data(data.utf8), symbol: "OLD3", realEstate: false, now: now, sourceURL: url)) }
    }
    func testMarketCacheRejectsFutureEntries() {
        let series = IndicatorSeries(indicator: .usd, points: [.init(date: now.addingTimeInterval(600), value: 5)], fetchedAt: now, sourceURL: url)
        XCTAssertTrue(MarketCache(indicators: [series]).validated(at: now).isEmpty)
    }
    func testCacheNormalizesDuplicateDatesAndRejectsUnexpectedSources() {
        let series = IndicatorSeries(indicator: .usd, points: [.init(date: now, value: 5), .init(date: now, value: 6)], fetchedAt: now, sourceURL: url)
        XCTAssertEqual(MarketCache(indicators: [series]).validated(at: now).first?.points.count, 1)
        var invalid = series; invalid.sourceURL = URL(string: "https://example.com")!
        XCTAssertTrue(MarketCache(indicators: [invalid]).validated(at: now).isEmpty)
    }
}
