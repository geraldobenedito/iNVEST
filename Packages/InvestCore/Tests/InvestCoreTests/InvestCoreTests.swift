import XCTest
import CryptoKit
@testable import InvestCore

final class InvestCoreTests: XCTestCase {
    let date = B3Importer.parseDate("24/11/2026")!
    func testAppliedQuoteRevaluesPortfolioWithoutRewritingTheStatement() throws {
        var position = Position(symbol: "PETR4", name: "Petrobras", assetClass: .brazilStocks,
                                quantity: 20, marketValue: 600, costBasis: 500, asOf: date)
        let timestamp = date.addingTimeInterval(3600)
        let quote = MarketQuote(symbol: "PETR4", name: "Petrobras", price: 35, changePercent: nil, timestamp: timestamp)
        XCTAssertTrue(position.applyMarketQuote(quote, now: timestamp))
        XCTAssertFalse(position.applyMarketQuote(quote, now: timestamp))
        XCTAssertEqual(position.marketValue, 600)
        XCTAssertEqual(position.costBasis, 500)
        XCTAssertEqual(position.asOf, date)
        XCTAssertEqual(position.valuationDate, timestamp)
        var portfolio = Portfolio()
        portfolio.positions = [position]
        let restored = try JSONDecoder().decode(Portfolio.self, from: JSONEncoder().encode(portfolio))
        XCTAssertEqual(restored.total, 700)
        XCTAssertEqual(JourneyEngine.dashboard(restored, scope: .family).wealth.knownNet, 700)
        position.quantity = 5
        XCTAssertEqual(position.currentValue, 175)

        var fixedIncome = Position(symbol: "PETR4", name: "Renda fixa", assetClass: .fixedIncome,
                                   quantity: 20, marketValue: 600, asOf: date)
        XCTAssertFalse(fixedIncome.applyMarketQuote(quote, now: timestamp))
    }

    func fixture(_ name: String, extension ext: String = "csv") -> URL {
        Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures")!
    }
    func testDecimalInputWithoutLocaleCorruption() {
        XCTAssertEqual(FinancialFormat.parse("R$ 1.234,56"), Decimal(string: "1234.56"))
        XCTAssertEqual(FinancialFormat.parse("31.5"), Decimal(string: "31.5"))
        XCTAssertEqual(FinancialFormat.parse("40,50"), Decimal(string: "40.5"))
        XCTAssertNil(FinancialFormat.parse("12abc"))
        XCTAssertNil(FinancialFormat.parse("-"))
        XCTAssertEqual(FinancialFormat.parse("0,1")! + FinancialFormat.parse("0,2")!, Decimal(string: "0.3"))
        for value: Decimal in [1000, 40000, Decimal(string: "10200.50")!] {
            XCTAssertEqual(FinancialFormat.parse(FinancialFormat.editable(value)), value)
        }
    }
    func testUnknownPriceDoesNotBecomeZeroLoss() {
        var portfolio = Portfolio()
        portfolio.positions = [.init(symbol: "PETR4", name: "Petrobras", assetClass: .brazilStocks,
                                     quantity: 100, marketValue: nil, costBasis: 3000)]
        XCTAssertNil(portfolio.unrealizedGain)
        XCTAssertEqual(portfolio.unpricedCount, 1)
        XCTAssertTrue(RadarEngine.insights(portfolio).contains { $0.id == "missing" })
    }
    func testPositionImportDoesNotInventCostBasisAndIsIdempotent() throws {
        let preview = try B3Importer.read(url: fixture("posicao"), asOf: date)
        XCTAssertEqual(preview.positions.count, 3)
        XCTAssertEqual(preview.positions.first?.symbol, "PETR4")
        XCTAssertTrue(preview.positions.allSatisfy { $0.costBasis == nil })
        let first = try B3Importer.applying(preview, to: Portfolio())
        let second = try B3Importer.applying(preview, to: first)
        XCTAssertEqual(second.total, Decimal(string: "15850.5"))
        XCTAssertEqual(second.positions.count, 3)
        XCTAssertEqual(second.imports.count, 1)
        XCTAssertEqual(second.history.count, 1)
        XCTAssertNil(second.unrealizedGain)
        XCTAssertEqual(preview.positions[2].maturity, B3Importer.parseDate("04/12/2026"))
    }
    func testRealXLSXContainerWithMultipleSheetsSparseCellsAndExcelDates() throws {
        let preview = try B3Importer.read(url: fixture("posicao", extension: "xlsx"), asOf: date)
        XCTAssertEqual(preview.sheets.count, 3)
        XCTAssertEqual(preview.positions.count, 3)
        XCTAssertEqual(preview.positions[0].quantity, 100)
        XCTAssertEqual(preview.positions[0].marketValue, 4050)
        XCTAssertEqual(preview.positions[1].assetClass, .realEstate)
        XCTAssertEqual(preview.positions[2].assetClass, .fixedIncome)
        XCTAssertEqual(preview.positions[2].marketValue, Decimal(string: "10200.5"))
        XCTAssertEqual(preview.positions[2].maturity, B3Importer.parseDate("04/12/2026"))
    }
    func testLegacySQLiteMigrationPreservesFileAndLargeIDsAndMissingPrice() throws {
        let url = fixture("legacy", extension: "db")
        let hash = SHA256.hash(data: try Data(contentsOf: url))
        let positions = try LegacyMigration.read(databaseURL: url)
        XCTAssertEqual(positions.count, 2)
        let first = try XCTUnwrap(positions.first)
        XCTAssertEqual(first.id, "legacy-40000")
        XCTAssertEqual(first.quantity, 40000)
        XCTAssertEqual(first.marketValue, 480000)
        XCTAssertEqual(first.costBasis, 400005)
        XCTAssertEqual(first.asOf, B3Importer.parseDate("20/11/2026 17:00"))
        XCTAssertNil(positions.last?.marketValue)
        XCTAssertEqual(hash, SHA256.hash(data: try Data(contentsOf: url)))
    }
    func testOverlappingMovementFilesPreserveIdenticalLegitimateRows() throws {
        var preview = try B3Importer.read(url: fixture("movimentacao"), asOf: date)
        XCTAssertFalse(preview.isPosition)
        let first = try B3Importer.applying(preview, to: Portfolio())
        XCTAssertEqual(first.movements.count, 3)
        XCTAssertEqual(RadarEngine.monthlyIncome(first, at: date), 100)
        preview.fingerprint = "different-file-with-overlapping-rows"
        let second = try B3Importer.applying(preview, to: first)
        XCTAssertEqual(second.movements.count, 3)
        XCTAssertEqual(second.imports.last?.movements, 0)
        XCTAssertTrue(second.positions.isEmpty)
    }
    func testDuplicateEconomicPositionsRequireReview() throws {
        let sheet = TableSheet(name: "Ações", rows: [["Produto", "Instituição", "Quantidade", "Valor Atualizado"],
                                                    ["PETR4", "X", "100", "4000"], ["PETR4", "X", "100", "4000"]])
        let preview = try B3Importer.parse(sheets: [sheet], filename: "x.csv", fingerprint: "x", asOf: date)
        XCTAssertFalse(preview.warnings.isEmpty)
        XCTAssertThrowsError(try B3Importer.applying(preview, to: Portfolio()))
    }
    func testSnapshotReplacesRatherThanAddsAndKeepsMovements() throws {
        var portfolio = Portfolio()
        portfolio.positions = [.init(symbol: "OLD3", name: "Antiga", assetClass: .brazilStocks, quantity: 1, marketValue: 100)]
        portfolio.movements = [.init(date: date, symbol: "OLD3", institution: "X", kind: .income, description: "Dividendo", quantity: 1, amount: 5)]
        let preview = try B3Importer.read(url: fixture("posicao"), asOf: date)
        let result = try B3Importer.applying(preview, to: portfolio)
        XCTAssertFalse(result.positions.contains { $0.symbol == "OLD3" })
        XCTAssertEqual(result.movements.count, 1)
    }
    func testOlderSnapshotCannotOverwriteNewestPosition() throws {
        let preview = try B3Importer.read(url: fixture("posicao"), asOf: date)
        let first = try B3Importer.applying(preview, to: Portfolio())
        var old = preview; old.fingerprint = "older-file"; old.asOf = date.addingTimeInterval(-86400)
        XCTAssertThrowsError(try B3Importer.applying(old, to: first))
        XCTAssertEqual(first.total, Decimal(string: "15850.5"))
    }
    func testAllocationTargetDifferenceIsNotAvailableCash() {
        var portfolio = Portfolio()
        portfolio.positions = [.init(symbol: "CDB", name: "CDB", assetClass: .fixedIncome, quantity: 1, marketValue: 10000)]
        let allocation = RadarEngine.allocation(portfolio)
        XCTAssertEqual(allocation.first?.adjustment, -7500)
        XCTAssertNil(portfolio.availableCash)
        XCTAssertTrue(RadarEngine.insights(portfolio).contains { $0.id == "cash" })
    }
    func testPlannedOrderDoesNotChangePositions() {
        var portfolio = Portfolio()
        portfolio.orders.append(.init(symbol: "PETR4", kind: .buy, quantity: 100))
        XCTAssertEqual(portfolio.total, 0)
        XCTAssertTrue(portfolio.positions.isEmpty)
    }
    func testCSVQuotedDelimitersAndNewlines() {
        let rows = B3Importer.parseCSV("Produto;Quantidade\n\"BANCO; TESTE\";10\n\"Nome\ncomposto\";20")
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[1][0], "BANCO; TESTE")
        XCTAssertEqual(rows[2][0], "Nome\ncomposto")
    }
    func testExcelDateAndEmptyRows() {
        XCTAssertNotNil(B3Importer.parseDate("46000"))
        XCTAssertNil(B3Importer.parseDate("31/02/2026"))
        XCTAssertThrowsError(try B3Importer.parse(sheets: [.init(name: "X", rows: [["a", "b"]])], filename: "x", fingerprint: "x", asOf: date))
    }
    func testQuoteContractPriceCurrencyRenameAndFutureDate() throws {
        func data(price: String = "40.68", currency: String = "BRL", changed: Bool = false, timestamp: String = "2026-11-23T19:00:00.000Z") -> Data {
            Data("""
            {"results":[{"requestedSymbol":"PETR4","symbol":"PETR4","changed":\(changed),"data":{"currency":"\(currency)","regularMarketPrice":\(price),"regularMarketTime":"\(timestamp)"}}]}
            """.utf8)
        }
        let quote = try MarketClient.decodeQuote(data(), requested: "PETR4", now: date)
        XCTAssertEqual(quote.price, Decimal(string: "40.68"))
        XCTAssertThrowsError(try MarketClient.decodeQuote(data(price: "0"), requested: "PETR4", now: date))
        XCTAssertThrowsError(try MarketClient.decodeQuote(data(currency: "USD"), requested: "PETR4", now: date))
        XCTAssertThrowsError(try MarketClient.decodeQuote(data(changed: true), requested: "PETR4", now: date))
        XCTAssertThrowsError(try MarketClient.decodeQuote(data(timestamp: "2026-12-01T12:00:00.000Z"), requested: "PETR4", now: date))
    }
}
