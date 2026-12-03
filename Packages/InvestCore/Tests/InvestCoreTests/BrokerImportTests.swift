import XCTest
@testable import InvestCore

final class BrokerImportTests:XCTestCase {
    let date=B3Importer.parseDate("25/11/2026")!
    func xp(_ hash:String="xp-fixture",quantity:String="10",account:String="demo-001")throws->ImportPreview {
        let rows=[
            ["", "", "", "", "", "Conta: \(account) | 25/11/2026, 12:00"],
            ["Cliente fictício","Total investido","Saldo disponível"], ["R$ 9.999,00","R$ 9.899,00","R$ 100,00"],
            ["Ações","","","","","","R$ 1.000,00"],
            ["Renda Variável Brasil","Saldo","% Alocação","Rentabilidade","Preço médio","Último preço (R$)","Qtd. total"],
            ["TEST3","R$ 100,00","","","R$ 8,00","R$ 10,00",quantity],
            ["Fundos de Investimentos"],
            ["Multimercados","","","Saldo","% Alocação","Valor aplicado","Saldo líquido"],
            ["Fundo Fictício FIM","","","R$ 200,00","","R$ 150,00","R$ 195,00"],
            ["Tesouro Direto"],
            ["Prefixado","Saldo","% Alocação","Valor aplicado","Quantidade","Disponível","Vencimento"],
            ["NTN-F jan/2030","R$ 300,00","","R$ 280,00","0,3","0,3","01/01/2030"],
            ["Fundos Imobiliários"],
            ["Fundos Listados","","Saldo","% Alocação","Preço médio (abertura)","Última cotação","Quantidade de Cotas"],
            ["EXEM11","","R$ 400,00","","R$ 90,00","R$ 100,00","4"],
            ["Renda Fixa"],
            ["Pós-Fixado","Saldo a mercado","% Alocação","Valor aplicado","Valor aplicado original","Rentabilidade a mercado","Data aplicação","Data vencimento","Quantidade","Preço Unitário"],
            ["CDB BANCO FICTÍCIO - JAN/2028","R$ 500,00","","R$ 450,00","R$ 450,00","CDI","01/01/2026","01/01/2028","0,5","R$ 1.000,00"],
            ["Dividendos, proventos e outras distribuições"], ["Proventos"], ["Ações"],
            ["Renda Variável Brasil","Provisionado","% Alocação","Valor provisionado bruto","Valor provisionado líquido","Evento","Previsão pagamento"],
            ["TEST3","10","","R$ 9,00","R$ 8,00","DIVIDENDO","25/11/2026"],
            ["Custódia Remunerada"], ["Ações e Fundos Imobiliários"],
            ["Renda Variável Brasil","","Valor total","% Alocação","Valor atual (PU)","Quantidade","Data de vencimento"],
            ["TEST3","","R$ 40,00","","R$ 10,00","4","24/11/2026"]]
        return try BrokerImporter.parseXP(sheets:[.init(name:"Posição",rows:rows)],filename:"xp.xlsx",fingerprint:hash,asOf:date)
    }
    func ubs(_ hash:String="ubs-fixture",blocked:String="0",currency:String="BRL")throws->ImportPreview {
        let rows=[
            ["ID","Issue Date (m/d/yyyy)","Type","Status","Granted","Outstanding","Today's Value @1.000,00 (BRL)","Available Value @1.000,00 (BRL)","Action"],
            ["grant","1/1/2026","Performance RSU","Granted","100","100","100.000,00","0,00",""],
            ["Source","Acquisition Date (m/d/yyyy)","Shares Available","Shares Unavailable","Cost / Other Basis (USD)","Available Value @1.000,00 (\(currency))","Action"],
            ["Total available shares value","","","","","5.000,00"], ["Shares"], ["Employee Stock Purchase Plan"],
            ["ESPP","5/1/2024","2",blocked,"123,456789","2.000,00"],
            ["Subtotal","","2","","","2.000,00"], ["Awards"],
            ["Performance RSU","1/1/2026","3","0","200,123456","3.000,00"],
            ["Subtotal","","3","","","3.000,00"],
            ["Source","Amount (BRL)","Action"], ["Other Holdings"], ["Cash","100,00"]]
        return try BrokerImporter.parseUBS(sheets:[.init(name:"Holdings",rows:rows)],filename:"ubs.xls",fingerprint:hash,asOf:date,symbol:"ACN",market:"NYSE",account:"test-account")
    }
    func apply(_ preview:ImportPreview,_ p:Portfolio=Portfolio(),choices:[String:String]=[:])throws->Portfolio {
        try ImportJournal.apply(ImportReconciliation.resolve(preview,in:p,choices:choices),to:p)
    }
    func testXPSectionsLoansForecastsAndCashNeverDoubleCount()throws {
        let preview=try xp(),p=try apply(preview)
        XCTAssertEqual(p.positions.count,5);XCTAssertEqual(p.total,1500)
        XCTAssertTrue(p.movements.isEmpty);XCTAssertTrue(p.wealthState.entries.isEmpty);XCTAssertNil(p.availableCash)
        let stock=try XCTUnwrap(p.positions.first{$0.symbol=="TEST3"})
        XCTAssertEqual(stock.quantity,10);XCTAssertEqual(stock.loanedQuantity,4);XCTAssertEqual(stock.costBasis,80)
        let fund=try XCTUnwrap(p.positions.first{$0.symbol=="Fundo Fictício FIM"})
        XCTAssertFalse(fund.brokerage!.quantityIsReported);XCTAssertNil(fund.unitPrice);XCTAssertEqual(fund.costBasis,150)
        XCTAssertEqual(p.positions.first{$0.symbol=="EXEM11"}?.assetClass,.realEstate)
        XCTAssertEqual(p.positions.first{$0.symbol.hasPrefix("NTN-F")}?.maturity,B3Importer.parseDate("01/01/2030"))
        XCTAssertEqual(preview.asOf,date);XCTAssertGreaterThanOrEqual(preview.warnings.count,3)
    }
    func testXPReimportRecoversPensionBalancesWithoutDuplicatingExistingPositions() throws {
        let rows = [
            ["Conta: teste | 25/11/2026"], ["Ações"],
            ["Ações Brasil", "Saldo", "% Alocação", "Qtd. total"],
            ["TEST3", "100,00", "10%", "10"],
            ["Previdência Privada", "", "", "", "", "", "300,00"],
            ["Pós-Fixado", "", "", "Saldo", "% Alocação", "Rendimento bruto", "Valor aplicado"],
            ["Fundo Seg FIC RF", "", "", "75,00", "", "25,00", "50,00"],
            ["Fundo Seg FIC RF", "", "", "125,00", "", "25,00", "100,00"],
            ["Multimercados", "", "", "Saldo", "% Alocação", "Rendimento bruto", "Valor aplicado"],
            ["Fundo Seg FIC FIM", "", "", "100,00", "", "25,00", "75,00"]
        ]
        let preview = try BrokerImporter.parseXP(sheets: [.init(name: "Sua carteira", rows: rows)],
                                               filename: "xp.xlsx", fingerprint: "xp-pension", asOf: date)
        let owner = FamilyPerson(name: "Titular de teste", cloudUserID: "test-user")
        var family = Portfolio()
        family.family = FamilyMetadata(name: "Família de teste", principal: owner)
        var original = preview
        original.positions = original.positions.filter { $0.symbol == "TEST3" }
        original.provider = .b3 // Legacy imports share parser version 3.
        let legacyPlan = ImportReviewEngine.prepare(original, canonical: family, ownerID: owner.id)
        let legacy = try FamilyImport.apply(legacyPlan.selection(), to: family, personID: owner.id)
        let correction = ImportReviewEngine.prepare(preview, canonical: legacy, ownerID: owner.id)
        XCTAssertFalse(correction.alreadyImported)
        XCTAssertEqual(correction.groups[.new]?.count, 2)
        XCTAssertEqual(correction.groups[.updated]?.count, 1)
        let updated = try FamilyImport.apply(correction.selection(), to: legacy, personID: owner.id)
        XCTAssertEqual(updated.positions.count, 3)
        XCTAssertEqual(updated.total, 400)
        let pensions = updated.positions.filter { $0.brokerage?.isPrivatePension == true }
        XCTAssertEqual(pensions.count, 2)
        XCTAssertTrue(pensions.allSatisfy { $0.unitPrice == nil && IncomeAssetKind.classify($0) == .pension })
        XCTAssertEqual(pensions.first { $0.symbol == "Fundo Seg FIC RF" }?.costBasis, 150)
        XCTAssertTrue(updated.movements.isEmpty)
        XCTAssertTrue(ImportReviewEngine.prepare(preview, canonical: updated, ownerID: owner.id).alreadyImported)
        let batch = try XCTUnwrap(updated.familyBatches?.last)
        XCTAssertNotEqual(batch.id, legacy.familyBatches?.last?.id)
        let undone = try FamilyUndo.preview(batch.id, in: updated)
        XCTAssertEqual(undone.positions, legacy.positions)
        XCTAssertEqual(undone.imports.first?.parserVersion, 3)
    }
    func testUBSOnlyAcquiredSharesAndUSDateAndOriginalUSDCost()throws {
        let p=try apply(ubs()),position=try XCTUnwrap(p.positions.first)
        XCTAssertEqual(p.positions.count,1);XCTAssertEqual(p.total,5000);XCTAssertEqual(position.quantity,5)
        XCTAssertNil(position.costBasis);XCTAssertNil(p.availableCash)
        XCTAssertEqual(position.brokerage?.market,"NYSE");XCTAssertEqual(position.brokerage?.securityKey,"NYSE:ACN")
        XCTAssertEqual(position.brokerage?.lots.count,2)
        XCTAssertEqual(position.brokerage?.lots.first?.date,B3Importer.parseDate("01/05/2024"))
        XCTAssertEqual(position.brokerage?.lots.first?.reportedCost,Decimal(string:"123.456789"))
        XCTAssertEqual(position.brokerage?.lots.first?.costCurrency,"USD")
    }
    func testUBSBlockedSharesDoNotInventFullValuationAndWrongCurrencyFails()throws {
        let p=try apply(ubs(blocked:"1"));XCTAssertEqual(p.positions[0].quantity,6);XCTAssertNil(p.positions[0].marketValue)
        XCTAssertThrowsError(try ubs(currency:"USD"))
        XCTAssertThrowsError(try BrokerImporter.parseUBS(sheets:[],filename:"bad",fingerprint:"bad",asOf:date,symbol:"",market:"NYSE"))
    }
    func testHTMLIsInertDecodesEntitiesAndRejectsBinaryXLS()throws {
        let rows=try BrokerImporter.htmlRows("<table><tr><th>Source</th><td>A&amp;B&nbsp;&#x41;&#66;<script>fetch('secret')</script></td></tr></table>")
        XCTAssertEqual(rows,[["Source","A&B AB"]])
        XCTAssertThrowsError(try BrokerImporter.htmlRows("not a table"))
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".xls")
        defer{try? FileManager.default.removeItem(at:url)}
        try Data([0xD0,0xCF,0x11,0xE0]).write(to:url)
        XCTAssertThrowsError(try BrokerImporter.read(url:url,provider:.ubs,asOf:date,symbol:"ACN",market:"NYSE",account:"test-account"))
    }
    func testUBSUsesReportTotalForCentRoundingAndBlocksMissingLots()throws {
        let base=["Source","Acquisition Date (m/d/yyyy)","Shares Available","Shares Unavailable","Cost / Other Basis (USD)","Available Value (BRL)"]
        func parse(_ total:String)throws->ImportPreview {
            try BrokerImporter.parseUBS(sheets:[.init(name:"Holdings",rows:[base,["Total","","","","",total],["ESPP","5/1/2024","2","0","100,00","1.000,01"],["ESPP","5/1/2024","3","0","100,00","1.500,01"]])],filename:"round.xls",fingerprint:"round",asOf:date,symbol:"ACN",market:"NYSE")
        }
        XCTAssertEqual(try parse("2.500,03").positions[0].marketValue,Decimal(string:"2500.03"))
        XCTAssertThrowsError(try parse("3.500,00"))
    }
    func testChangedQuantityWithoutCostDoesNotRetainWrongTotalCost()throws {
        let original=try apply(xp()),raw=try b3(hash:"new-b3")
        var incoming=raw;incoming.positions[0].quantity=12
        let stock=original.positions.first{$0.symbol=="TEST3"}!
        let result=try apply(incoming,original,choices:[incoming.positions[0].id:stock.id])
        XCTAssertNil(result.positions.first{$0.symbol=="TEST3"}?.costBasis)
    }
    func testRawBrokerPreviewCannotBypassReconciliation()throws {
        XCTAssertThrowsError(try ImportJournal.apply(xp(),to:Portfolio()))
    }
    func b3(account:String="",hash:String="b3-fixture")throws->ImportPreview {
        try B3Importer.parse(sheets:[.init(name:"Ações",rows:[["Produto","Instituição","Conta","Quantidade","Valor Atualizado"],["TEST3","XP INVESTIMENTOS CCTVM S/A",account,"10","100"]])],filename:"b3.xlsx",fingerprint:hash,asOf:date)
    }
    func testB3ThenXPAutoMatchesUniqueListedHoldingWithoutAccountAndReusesIdentity()throws {
        let original=try apply(b3()),preview=try xp()
        let stock=try XCTUnwrap(preview.positions.first{$0.symbol=="TEST3"})
        XCTAssertEqual(ImportReconciliation.matches(preview,in:original).first{$0.id==stock.id}?.automaticID,original.positions[0].id)
        let result=try apply(preview,original)
        XCTAssertEqual(result.positions.count,5);XCTAssertEqual(result.total,1500)
        XCTAssertEqual(result.positions.first{$0.symbol=="TEST3"}?.id,original.positions[0].id)
        XCTAssertEqual(result.positions.first{$0.symbol=="TEST3"}?.institution,original.positions[0].institution)
    }
    func testXPThenB3PreservesOtherHoldingsAndUBS()throws {
        var original=try apply(xp());original=try apply(ubs(),original)
        let incoming=try b3(),stock=try XCTUnwrap(original.positions.first{$0.symbol=="TEST3"})
        let result=try apply(incoming,original,choices:[incoming.positions[0].id:stock.id])
        XCTAssertEqual(result.positions.count,6);XCTAssertEqual(result.total,6500)
        XCTAssertEqual(result.positions.first{$0.symbol=="TEST3"}?.costBasis,80)
    }
    func testKnownAccountAutoMatchesDifferentAccountsStaySeparateAndOtherBankPreserved()throws {
        let original=try apply(b3(account:"demo-001")),result=try apply(xp(),original)
        XCTAssertEqual(original.positions[0].brokerage?.accountKey,result.positions.first{$0.symbol=="TEST3" && $0.brokerage?.provider == .xp}?.brokerage?.accountKey)
        XCTAssertEqual(result.positions.count,5)
        var other=try b3(account:"another-account",hash:"other-account-file");other.positions[0].id="other-account"
        let separate=try apply(other,result);XCTAssertEqual(separate.positions.count,6)
        var bank=try b3(hash:"other-bank-file");bank.positions[0].id="other-bank";bank.positions[0].institution="Outro Banco"
        XCTAssertEqual(try apply(bank,result).positions.count,6)
    }
    func testReimportNewFilenameUpdatesRatherThanAddingAndOldDatesBlocked()throws {
        let original=try apply(xp()),new=try xp("renamed",quantity:"12"),updated=try apply(new,original)
        XCTAssertEqual(updated.positions.count,5);XCTAssertEqual(updated.positions.first{$0.symbol=="TEST3"}?.quantity,12)
        XCTAssertEqual(try apply(new,updated).wealthState.journal.count,updated.wealthState.journal.count)
        var old=try xp("older");old.asOf=date.addingTimeInterval(-86400);old.positions=old.positions.map{var p=$0;p.asOf=old.asOf;return p}
        XCTAssertThrowsError(try apply(old,updated))
    }
    func testAmbiguousPrivateDebtAndDuplicateTargetsRequireReview()throws {
        let preview=try xp();var existing=Portfolio();var bond=preview.positions.last!
        bond.id="b3-bond";bond.symbol="CERTIFICATE-001";bond.brokerage=nil;existing.positions=[bond]
        XCTAssertThrowsError(try apply(preview,existing))
        let matched=try apply(preview,existing,choices:[preview.positions.last!.id:bond.id])
        XCTAssertEqual(matched.positions.count,5)
        var duplicate=preview;var second=preview.positions.last!;second.id="second";duplicate.positions=[preview.positions.last!,second]
        XCTAssertThrowsError(try apply(duplicate,existing,choices:[preview.positions.last!.id:bond.id,second.id:bond.id]))
    }
    func testUndoRestoresExactPositionsAndPreservesUnrelatedChanges()throws {
        let original=try apply(b3(account:"demo-001")),updated=try apply(xp(),original)
        var current=updated
        current.positions.append(Position(id:"independent",symbol:"OTHER",name:"Other",assetClass:.other,quantity:1,marketValue:900,asOf:date))
        var w=current.wealthState;var property=PropertyAsset();property.value=10000;w.properties=[property];current.wealthState=w
        let undone=try ImportJournal.undo(updated.wealthState.journal.last!.id,in:current)
        XCTAssertEqual(undone.positions.first{$0.id==original.positions[0].id},original.positions[0])
        XCTAssertEqual(undone.positions.count,2);XCTAssertEqual(undone.wealthState.properties.count,1)
    }
    func testB3AndXPHaveSeparateMilestonesAndUndoRemovesOnlyItsOwn() throws {
        var base = Portfolio()
        var property = PropertyAsset()
        property.value = 50_000
        base.wealthState.properties = [property]
        var debt = Liability()
        debt.balance = 20_000
        base.wealthState.liabilities = [debt]
        base.availableCash = 750
        let b3Portfolio = try apply(b3(account: "demo-001"), base)
        let xpPortfolio = try apply(xp(), b3Portfolio)
        let reloaded = try JSONDecoder().decode(Portfolio.self, from: JSONEncoder().encode(xpPortfolio))
        let events = PortfolioTimeline.importPoints(in: reloaded, scope: .family)
        XCTAssertEqual(events.map { $0.snapshot.source }, ["B3 · Posições", "XP Investimentos · Posições"])
        XCTAssertEqual(events.map { $0.snapshot.total }, [b3Portfolio.total + 30_750, xpPortfolio.total + 30_750])
        XCTAssertEqual(events.map(\.statementDate), [date, date])
        XCTAssertEqual(Set(events.map(\.id)).count, 2)
        XCTAssertTrue(MarketClient.brazilCalendar.isDate(events[0].snapshot.date, inSameDayAs: events[1].snapshot.date))

        let daily = ValuationSnapshot(date: events[1].snapshot.date.addingTimeInterval(0.1), total: events[1].snapshot.total,
                                      source: "Patrimônio registrado", isPartial: events[1].snapshot.isPartial)
        XCTAssertEqual(PortfolioTimeline.combining([daily], with: events).count, 2)
        let undone = try ImportJournal.undo(try XCTUnwrap(reloaded.wealthState.journal.last?.id), in: reloaded)
        XCTAssertEqual(PortfolioTimeline.importPoints(in: undone, scope: .family).map(\.id), [events[0].id])
    }

    func testMovementMilestoneKeepsTheLastValuationAndSkipsDuplicateTrades() throws {
        let base = try apply(b3(account: "demo-001"))
        var preview = ImportPreview(fingerprint: "trades", filename: "trades.csv", positions: [], movements: [
            .init(date: date, symbol: "TEST3", institution: "XP", kind: .sell, description: "Venda", quantity: 1, amount: 24)
        ], warnings: [], sheets: [], asOf: date, isPosition: false)
        let after = try ImportJournal.apply(preview, to: base)
        let event = try XCTUnwrap(PortfolioTimeline.importPoints(in: after, scope: .family).last)
        XCTAssertEqual(event.snapshot.source, "B3 · Movimentações")
        XCTAssertEqual(event.snapshot.total, base.total)
        XCTAssertNil(event.statementDate)
        preview.fingerprint = "overlap"
        let overlap = try ImportJournal.apply(preview, to: after)
        XCTAssertEqual(PortfolioTimeline.importPoints(in: overlap, scope: .family).count, 2)
        preview.fingerprint = "settlement"
        preview.movements = [.init(date: date, symbol: "TEST3", institution: "XP", kind: .transfer,
                                   description: "Transferência - Liquidação", quantity: 1, amount: 30)]
        let settlement = try ImportJournal.apply(preview, to: overlap)
        XCTAssertEqual(PortfolioTimeline.importPoints(in: settlement, scope: .family).count, 3)
    }
    func testJointHoldingImportRequiresIntegralConfirmationAndNeverMultipliesShares()throws {
        let a=FamilyPerson(id:"a",name:"Ana",cloudUserID:"a"),b=FamilyPerson(id:"b",name:"Bruno",cloudUserID:"b")
        var base=try apply(xp());base.family=FamilyMetadata(id:"family",name:"Demo",principal:a);base.family?.people.append(b)
        try FamilyLedger.assignUnowned(&base,to:"a")
        let stock=base.positions.first{$0.symbol=="TEST3"}!
        base.family?.assignments["position:"+stock.id]=[.init("a",30),.init("b",70)]
        var incoming=try xp("joint-update");incoming.positions=[incoming.positions.first{$0.symbol=="TEST3"}!];incoming.positions[0].marketValue=300
        incoming=FamilyImport.scoped(incoming,to:"a")
        let owner=FamilyLedger.projection(base,personID:"a")
        XCTAssertThrowsError(try ImportReconciliation.resolve(incoming,in:owner))
        incoming.confirmedJointPositions=[stock.id]
        incoming=try ImportReconciliation.resolve(incoming,in:owner)
        let updated=try FamilyImport.apply(incoming,to:base,personID:"a")
        XCTAssertEqual(updated.positions.count,base.positions.count)
        XCTAssertEqual(updated.positions.first{$0.id==stock.id}?.marketValue,300)
        XCTAssertEqual(updated.positions.first{$0.id==stock.id}?.quantity,10)
        XCTAssertEqual(FamilyLedger.projection(updated,personID:"a").positions.first{$0.id==stock.id}?.marketValue,90)
        XCTAssertEqual(FamilyLedger.projection(updated,personID:"b").positions.first{$0.id==stock.id}?.marketValue,210)
        XCTAssertEqual(updated.family?.assignments["position:"+stock.id],base.family?.assignments["position:"+stock.id])
        let personEvents = PortfolioTimeline.importPoints(in: updated, scope: .person("b"))
        XCTAssertEqual(personEvents.last?.snapshot.total, 210)
        XCTAssertEqual(personEvents.last?.previousAmount, (stock.currentValue ?? 0) * 70 / 100)
        let familyEvent = PortfolioTimeline.importPoints(in: updated, scope: .family).last
        XCTAssertEqual(familyEvent?.snapshot.total, updated.total)
        XCTAssertEqual(familyEvent?.previousAmount, base.total)
        let recovery = FamilyLedger.recovery(updated, personID: "a")
        let recoveredRecord = try XCTUnwrap(recovery.imports.first { $0.id == incoming.fingerprint })
        XCTAssertNil(recoveredRecord.wealthMilestone?.family)
        XCTAssertTrue(recoveredRecord.wealthMilestone?.members.isEmpty == true)
        XCTAssertThrowsError(try FamilyImport.apply(incoming,to:base,personID:"b"))
        var edited=updated;let index=edited.positions.firstIndex{$0.id==stock.id}!;edited.positions[index].marketValue=999
        XCTAssertEqual(try FamilyImport.apply(incoming,to:edited,personID:"a").positions[index].marketValue,999)
        let undone=try FamilyUndo.preview("owner-a-joint-update",in:updated)
        XCTAssertEqual(undone.positions.first{$0.id==stock.id},stock)
        XCTAssertTrue(PortfolioTimeline.importPoints(in: undone, scope: .person("b")).isEmpty)
    }
    func testFamilyReconciliationIsOwnerScopedAndUndoKeepsOtherAdult()throws {
        let a=FamilyPerson(id:"a",name:"Ana",cloudUserID:"a"),b=FamilyPerson(id:"b",name:"Bruno",cloudUserID:"b")
        var base=Portfolio();base.family=FamilyMetadata(id:"family",name:"Demo",principal:a);base.family?.people.append(b)
        let preview=try xp()
        for person in ["a","b"] {
            let scoped=FamilyImport.scoped(preview,to:person),owner=FamilyLedger.projection(base,personID:person)
            base=try FamilyImport.apply(ImportReconciliation.resolve(scoped,in:owner),to:base,personID:person)
        }
        XCTAssertEqual(base.positions.count,10);XCTAssertEqual(base.total,3000)
        var next=try xp("update",quantity:"12");next=FamilyImport.scoped(next,to:"a")
        next=try ImportReconciliation.resolve(next,in:FamilyLedger.projection(base,personID:"a"))
        let updated=try FamilyImport.apply(next,to:base,personID:"a")
        XCTAssertEqual(updated.positions.count,10)
        XCTAssertTrue(updated.positions.allSatisfy{!$0.id.contains("owner-a-owner-a-")})
        let undone=try FamilyUndo.preview("owner-a-update",in:updated)
        XCTAssertEqual(FamilyLedger.projection(undone,personID:"a").positions.first{$0.symbol=="TEST3"}?.quantity,10)
        XCTAssertEqual(FamilyLedger.projection(undone,personID:"b").positions.first{$0.symbol=="TEST3"}?.quantity,10)
        XCTAssertEqual(try FamilyLedger.portfolio(FamilyLedger.entities(updated)).positions.sorted{$0.id<$1.id},updated.positions.sorted{$0.id<$1.id})
    }
}
