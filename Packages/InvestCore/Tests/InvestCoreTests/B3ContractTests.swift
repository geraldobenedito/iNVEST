import XCTest
@testable import InvestCore

final class B3ContractTests: XCTestCase {
    let date = B3Importer.parseDate("24/11/2026")!
    func parse(_ sheets: [TableSheet], hash: String = "fixture") throws -> ImportPreview {
        try B3Importer.parse(sheets: sheets, filename: "fixture.csv", fingerprint: hash, asOf: date)
    }
    func stocks(quantity: String = "20", unavailable: String = "-", reason: String = "-") -> TableSheet {
        .init(name: "Acoes", rows: [["Produto", "Instituição", "Conta", "Código de Negociação", "Quantidade", "Quantidade Indisponível", "Motivo", "Valor Atualizado"],
                                   ["TEST3 - EMPRESA EXEMPLO", "Corretora Exemplo", "0001", "TEST3", quantity, unavailable, reason, NSDecimalNumber(decimal: Decimal(string: quantity)! * 10).stringValue]])
    }
    func loans(_ rows: [[String]]) -> TableSheet {
        .init(name: "Empréstimos", rows: [["Produto", "Instituição", "Natureza", "Número de Contrato", "Quantidade", "Preço de Fechamento", "Valor Atualizado", "Data de vencimento"]] + rows)
    }
    func testDistinctCertificatesOfSameBankCanBeImported() throws {
        let sheet = TableSheet(name: "Renda Fixa", rows: [
            ["Produto", "Instituição", "Emissor", "Código", "Vencimento", "Quantidade", "Valor Atualizado CURVA"],
            ["CDB - BANCO EXEMPLO", "Corretora Exemplo", "Banco Exemplo", "CDB-001", "04/12/2026", "10", "1000"],
            ["CDB - BANCO EXEMPLO", "Corretora Exemplo", "Banco Exemplo", "CDB-002", "04/12/2027", "20", "2100"]])
        let preview = try parse([sheet])
        let portfolio = try B3Importer.applying(preview, to: Portfolio())
        XCTAssertEqual(portfolio.positions.count, 2)
        XCTAssertEqual(Set(portfolio.positions.map(\.symbol)), ["CDB-001", "CDB-002"])
        XCTAssertEqual(portfolio.total, 3100)
        XCTAssertTrue(portfolio.positions.allSatisfy { $0.assetClass == .fixedIncome })
    }
    func testMultipleDonorContractsAndAvailableCustodyRemainDistinct() throws {
        let loan = loans([
            ["TEST3 - EMPRESA EXEMPLO", "Corretora Exemplo", "Doador", "C1", "10", "10", "100", "04/12/2026"],
            ["TEST3 - EMPRESA EXEMPLO", "Corretora Exemplo", "Doador", "C2", "30", "10", "300", "05/12/2026"]])
        let portfolio = try B3Importer.applying(parse([stocks(), loan]), to: Portfolio())
        XCTAssertEqual(portfolio.positions.count, 3)
        XCTAssertEqual(portfolio.positions.map(\.quantity).reduce(0, +), 60)
        XCTAssertEqual(portfolio.total, 600)
        let lent = portfolio.positions.filter { $0.loanedQuantity != nil }
        XCTAssertEqual(lent.count, 2)
        XCTAssertTrue(lent.allSatisfy { $0.maturity == nil && $0.assetClass == .brazilStocks })
    }
    func testLoanAlreadyIncludedInCustodyIsNotAddedTwice() throws {
        let loan = loans([["TEST3", "Corretora Exemplo", "Doador", "C1", "30", "10", "300", "04/12/2026"]])
        let portfolio = try B3Importer.applying(parse([stocks(quantity: "100", unavailable: "30", reason: "Empréstimo"), loan]), to: Portfolio())
        XCTAssertEqual(portfolio.positions.count, 1)
        XCTAssertEqual(portfolio.total, 1000)
        XCTAssertEqual(portfolio.positions.first?.loanedQuantity, 30)
    }
    func testUnclearLoanOverlapIsNotGuessedAndBorrowerIsNotOwnedWealth() throws {
        let loan = loans([["TEST3", "Corretora Exemplo", "Doador", "C1", "20", "10", "200", "04/12/2026"]])
        XCTAssertThrowsError(try parse([stocks(quantity: "100", unavailable: "30", reason: "Empréstimo"), loan]))
        let borrowed = loans([["TEST3", "Corretora Exemplo", "Tomador", "C1", "20", "10", "200", "04/12/2026"]])
        let portfolio = try B3Importer.applying(parse([stocks(), borrowed]), to: Portfolio())
        XCTAssertEqual(portfolio.total, 200)
        XCTAssertEqual(portfolio.positions.count, 1)
    }
    func testSameContractTwiceStillRequiresReview() throws {
        let row = ["TEST3", "Corretora Exemplo", "Doador", "C1", "20", "10", "200", "04/12/2026"]
        let preview = try parse([loans([row, row])])
        XCTAssertThrowsError(try B3Importer.applying(preview, to: Portfolio()))
    }
    func testSeparateCustodyAccountsAreNotFalseDuplicates() throws {
        var sheet = stocks()
        var second = sheet.rows[1]; second[2] = "0002"; sheet.rows.append(second)
        let portfolio = try B3Importer.applying(parse([sheet]), to: Portfolio())
        XCTAssertEqual(portfolio.positions.count, 2)
        XCTAssertEqual(portfolio.total, 400)
    }
    func testB3SummaryFooterIsNotAPositionOrMissingProductWarning() throws {
        var sheet = stocks()
        sheet.rows += [["", "", "", "", "", "", "", "Total"], ["", "", "", "", "", "", "", "200"]]
        let preview = try parse([sheet])
        XCTAssertEqual(preview.positions.count, 1)
        XCTAssertTrue(preview.warnings.isEmpty)
        var malformed = stocks()
        malformed.rows.append(["", "Corretora Exemplo", "0001", "", "10", "", "", "100"])
        XCTAssertEqual(try parse([malformed]).warnings.count, 1)
    }
    func testPortfolioSavedByPreviousVersionRemainsReadable() throws {
        var portfolio = try B3Importer.applying(parse([stocks(), movementSheet()]), to: Portfolio())
        portfolio.movements.removeAll { $0.amount == nil }
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(portfolio)) as? [String: Any])
        json["positions"] = (json["positions"] as! [[String: Any]]).map { row in
            row.filter { !["importIdentity", "loanedQuantity"].contains($0.key) }
        }
        json["movements"] = (json["movements"] as! [[String: Any]]).map { row in
            row.filter { $0.key != "legacyImportID" }
        }
        json["imports"] = (json["imports"] as! [[String: Any]]).map { row in
            row.filter { $0.key != "parserVersion" }
        }
        let decoded = try JSONDecoder().decode(Portfolio.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.total, portfolio.total)
        XCTAssertNil(decoded.positions.first?.importIdentity)
        XCTAssertNil(decoded.imports.first?.parserVersion)
        XCTAssertEqual(try B3Importer.applying(parse([movementSheet()]), to: decoded).movements.count, 3)
    }
    func testNonfinancialEventsKeepUnknownAmountsAndInterestIsIncome() throws {
        let sheet = movementSheet()
        let preview = try parse([sheet])
        let portfolio = try B3Importer.applying(preview, to: Portfolio())
        XCTAssertFalse(preview.isPosition)
        XCTAssertEqual(portfolio.movements.count, 3)
        XCTAssertEqual(portfolio.movements.filter { $0.amount == nil }.count, 1)
        XCTAssertEqual(RadarEngine.monthlyIncome(portfolio, at: date), 50)
        XCTAssertTrue(portfolio.positions.isEmpty)
        let data = try JSONEncoder().encode(portfolio)
        XCTAssertEqual(try JSONDecoder().decode(Portfolio.self, from: data).movements.filter { $0.amount == nil }.count, 1)
    }
    func testRepairingOldImportAddsMissingEventsWithoutDuplicatingRenamedIDs() throws {
        let preview = try parse([movementSheet()])
        var old = Portfolio()
        old.movements = preview.movements.filter { $0.amount != nil }.map { m in
            var old = m; old.id = m.legacyImportID ?? m.id; old.kind = .other
            if old.symbol == "B3SA3" { old.symbol = "B3SA3 - BOLSA EXEMPLO" }
            return old
        }
        old.imports = [.init(id: preview.fingerprint, name: "fixture.csv", asOf: date, positions: 0, movements: 2)]
        let repaired = try B3Importer.applying(preview, to: old)
        XCTAssertEqual(repaired.movements.count, 3)
        XCTAssertEqual(repaired.movements.filter { $0.symbol == "B3SA3" }.count, 2)
        XCTAssertEqual(RadarEngine.monthlyIncome(repaired, at: date), 50)
        XCTAssertEqual(repaired.imports.count, 1)
        XCTAssertEqual(repaired.imports.first?.parserVersion, B3Importer.parserVersion)
        XCTAssertEqual(try B3Importer.applying(preview, to: repaired).movements.count, 3)
    }
    func testCodeWithDigitsAndFundAndDomesticETFClassification() {
        XCTAssertEqual(B3Importer.extractSymbol("B3SA3 - EMPRESA"), "B3SA3")
        XCTAssertEqual(B3Importer.classify(product: "B3SA3 - EMPRESA", sheet: "Acoes"), .brazilStocks)
        XCTAssertEqual(B3Importer.classify(product: "TEST3 - EMPRESA BALCÃO", sheet: "Acoes"), .brazilStocks)
        XCTAssertEqual(B3Importer.classify(product: "SMAL11 - ÍNDICE", sheet: "ETF", type: "Ações"), .brazilStocks)
        XCTAssertEqual(B3Importer.classify(product: "TEST11 - FDO INV IMOB", sheet: "Fundo de Investimento"), .realEstate)
        XCTAssertEqual(B3Importer.classify(product: "TEST11 - CRI FII", sheet: "Fundo de Investimento"), .realEstate)
        XCTAssertEqual(B3Importer.classify(product: "TEST11 - ÍNDICE", sheet: "ETF", type: "Internacional"), .global)
    }
    private func movementSheet() -> TableSheet {
        .init(name: "Movimentação", rows: [
            ["Entrada/Saída", "Data", "Movimentação", "Produto", "Instituição", "Quantidade", "Valor da Operação"],
            ["Credito", "23/11/2026", "Transferência", "B3SA3 - BOLSA EXEMPLO", "Corretora Exemplo", "10", "-"],
            ["Credito", "23/11/2026", "Transferência - Liquidação", "B3SA3 - BOLSA EXEMPLO", "Corretora Exemplo", "10", "100"],
            ["Credito", "23/11/2026", "Juros", "Tesouro Exemplo", "Corretora Exemplo", "1", "50"]])
    }
}
