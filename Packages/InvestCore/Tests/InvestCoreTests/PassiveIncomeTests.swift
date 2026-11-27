import XCTest
@testable import InvestCore

final class PassiveIncomeTests:XCTestCase {
    let now=B3Importer.parseDate("26/11/2026")!
    func base()->Portfolio {
        var p=Portfolio();p.availableCash=0;p.cashConfirmedAt=now
        p.positions=[.init(id:"fii",symbol:"DEMO11",name:"FII",institution:"Corretora",assetClass:.realEstate,quantity:1000,marketValue:100000,asOf:now),
                     .init(id:"cdb",symbol:"CDB-1",name:"CDB Banco",assetClass:.fixedIncome,quantity:1,marketValue:200000,asOf:now),
                     .init(id:"coupon",symbol:"NTN-F jan/2037",name:"Tesouro Prefixado com Juros Semestrais",institution:"Corretora",assetClass:.fixedIncome,quantity:50,marketValue:50000,asOf:now),
                     .init(id:"principal",symbol:"IPCA2045",name:"Tesouro IPCA+ (NTN-B Principal)",assetClass:.fixedIncome,quantity:50,marketValue:50000,asOf:now)]
        var home=PropertyAsset();home.name="Alugado";home.value=500000;home.rentalAmount=3000;home.asOf=now
        var lot=PropertyAsset();lot.name="Lote";lot.kind="Lote";lot.purpose="Sem receita";lot.value=200000;lot.asOf=now
        p.wealthState.properties=[home,lot]
        var debt=Liability();debt.propertyID=home.id;debt.balance=100000;p.wealthState.liabilities=[debt]
        for m in 1...12 {p.movements.append(.init(id:"div-\(m)",date:JourneyEngine.calendar.date(byAdding:.month,value:-m,to:now)!,symbol:"DEMO11",institution:"Corretora",kind:.income,description:"Rendimento",quantity:1000,amount:900))}
        for m in [3,9] {p.movements.append(.init(id:"coupon-\(m)",date:JourneyEngine.calendar.date(byAdding:.month,value:-m,to:now)!,symbol:"NTN-F jan/2037",institution:"Corretora",kind:.income,description:"Juros semestrais",quantity:50,amount:1500))}
        return p
    }
    func cover(_ p:inout Portfolio) {
        let end=JourneyEngine.monthStart(now),start=JourneyEngine.calendar.date(byAdding:.month,value:-12,to:end)!,through=end.addingTimeInterval(-1)
        p.journeyState.coverage=[.init(ownerID:nil,from:start,through:through,digest:JourneyEngine.receiptDigest(p,from:start,through:through))]
    }
    func testEntireWealthAndRecurringIncomeUseOnlyProductiveDenominator() {
        var p=base();cover(&p)
        let d=JourneyEngine.dashboard(p,scope:.family,now:now),income=d.passive
        XCTAssertEqual(d.wealth.knownGross,1100000);XCTAssertEqual(d.wealth.knownNet,1000000)
        XCTAssertEqual(income.paperMonthly,1150);XCTAssertEqual(income.rentMonthly,3000);XCTAssertEqual(income.monthlyGross,4150)
        XCTAssertEqual(income.productiveValue,650000)
        XCTAssertEqual(FinancialFormat.double(income.monthlyRate!),4150.0/650000*100,accuracy:1e-10)
        XCTAssertEqual(income.annualRate!,income.monthlyRate!*12);XCTAssertFalse(income.isPartial)
        XCTAssertEqual(income.assets.first{$0.id=="position:cdb"}?.asset.purpose,.accumulates)
        XCTAssertEqual(income.assets.first{$0.id=="position:principal"}?.asset.purpose,.accumulates)
        XCTAssertEqual(income.assets.first{$0.asset.name=="Lote"}?.asset.purpose,.accumulates)
    }
    func testContractRentIsMonthlyIncomeWithoutManufacturingAReceivedEntry() {
        let p=base(),before=p.wealthState.entries.count
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.family,now:now).rentMonthly,3000)
        XCTAssertEqual(IncomeEngine.actual(p,month:now),0);XCTAssertEqual(p.wealthState.entries.count,before)
    }
    func testLeaseLimitsEstimatedRentButPreservesRecordedReceipts() throws {
        var portfolio = base()
        let calendar = JourneyEngine.calendar
        let start = calendar.date(byAdding: .day, value: 1, to: now)!
        let end = calendar.date(byAdding: .day, value: 2, to: now)!
        let nextDay = calendar.date(byAdding: .day, value: 1, to: end)!
        portfolio.wealthState.properties[0].leaseStart = start
        portfolio.wealthState.properties[0].leaseEnd = end
        XCTAssertEqual(PassiveIncomeEngine.overview(portfolio, scope: .family, now: now).rentMonthly, 0)
        XCTAssertEqual(PassiveIncomeEngine.overview(portfolio, scope: .family, now: start).rentMonthly, 3000)
        XCTAssertEqual(PassiveIncomeEngine.externalMonthly(portfolio, at: end.addingTimeInterval(3600)), 3000)
        XCTAssertEqual(PassiveIncomeEngine.externalMonthly(portfolio, at: nextDay), 0)
        var rent = CashEntry()
        rent.amount = 2500
        rent.date = start
        rent.received = true
        rent.recurring = true
        rent.propertyID = portfolio.wealthState.properties[0].id
        portfolio.wealthState.entries = [rent]
        XCTAssertEqual(PassiveIncomeEngine.externalMonthly(portfolio, at: end), 2500)
        XCTAssertEqual(PassiveIncomeEngine.externalMonthly(portfolio, at: nextDay), 0)
        XCTAssertEqual(JourneyEngine.income(portfolio, scope: .family, now: nextDay).month, 2500)
    }
    func testRecurringRentAndContractAreCountedOnceIncludingDifferentOwnerAllocations()throws {
        var p=base();p.positions=[];p.wealthState.properties=Array(p.wealthState.properties.prefix(1));p.wealthState.liabilities=[]
        let a=FamilyPerson(id:"a",name:"Ana",cloudUserID:"a"),b=FamilyPerson(id:"b",name:"Bruno",cloudUserID:"b")
        p.family=FamilyMetadata(id:"f",name:"Casa",principal:a);p.family?.people.append(b)
        var rent=CashEntry();rent.propertyID=p.wealthState.properties[0].id;rent.amount=2500;rent.recurring=true;rent.date=now.addingTimeInterval(-86400);p.wealthState.entries=[rent]
        try FamilyLedger.assignUnowned(&p,to:"a")
        let propertyKey="property:"+p.wealthState.properties[0].id.uuidString
        p.family?.assignments[propertyKey]=[.init("a",60),.init("b",40)]
        let family=PassiveIncomeEngine.overview(p,scope:.family,now:now),first=PassiveIncomeEngine.overview(p,scope:.person("a"),now:now),second=PassiveIncomeEngine.overview(p,scope:.person("b"),now:now)
        XCTAssertEqual(family.monthlyGross,2500);XCTAssertEqual(first.monthlyGross,2500);XCTAssertEqual(second.monthlyGross,0)
        XCTAssertEqual(first.monthlyGross+second.monthlyGross,family.monthlyGross)
        XCTAssertEqual(family.jointValue,500000);XCTAssertEqual(first.jointValue,300000);XCTAssertEqual(second.jointValue,200000)
    }
    func testFamilyContractUsesDeclaredPropertyOwnershipAndEconomicShares()throws {
        var p=base();p.positions=[];p.wealthState.properties=Array(p.wealthState.properties.prefix(1));p.wealthState.liabilities=[]
        p.wealthState.properties[0].ownership=50
        let a=FamilyPerson(id:"a",name:"Ana",cloudUserID:"a"),b=FamilyPerson(id:"b",name:"Bruno",cloudUserID:"b")
        p.family=FamilyMetadata(name:"Casa",principal:a);p.family?.people.append(b);try FamilyLedger.assignUnowned(&p,to:"a")
        let propertyKey="property:"+p.wealthState.properties[0].id.uuidString
        p.family?.assignments[propertyKey]=[.init("a",60),.init("b",40)]
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.family,now:now).rentMonthly,1500)
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.person("a"),now:now).rentMonthly,900)
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.person("b"),now:now).rentMonthly,600)
    }
    func testVacancyAndEndedRecurringScheduleDoNotRestartContractRent() {
        var p=base();p.wealthState.properties[0].occupied=false
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.family,now:now).rentMonthly,0)
        p.wealthState.properties[0].occupied=true
        var rent=CashEntry();rent.propertyID=p.wealthState.properties[0].id;rent.amount=2500;rent.recurring=true;rent.date=now.addingTimeInterval(-100000);rent.endDate=now.addingTimeInterval(-1);p.wealthState.entries=[rent]
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.family,now:now).rentMonthly,0)
    }
    func testUnpricedOrMissingDistributionDataStayUnknownAndPrincipalIsNotIncome() {
        var p=base();p.movements=[]
        let partial=PassiveIncomeEngine.overview(p,scope:.family,now:now)
        XCTAssertTrue(partial.isPartial);XCTAssertNil(partial.assets.first{$0.id=="position:fii"}?.monthlyIncome)
        p.positions[0].marketValue=nil
        XCTAssertNil(PassiveIncomeEngine.overview(p,scope:.family,now:now).monthlyRate)
        p.movements=[.init(date:now.addingTimeInterval(-30*86400),symbol:"DEMO11",institution:"Corretora",kind:.income,description:"Amortização",quantity:10,amount:99999)]
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.family,now:now).paperMonthly,0)
    }
    func testSoldAssetsAndFutureReceivablesDoNotInflateHistoricalRecurringIncome() {
        var p=base()
        p.movements.append(.init(date:now.addingTimeInterval(-30*86400),symbol:"SOLD3",institution:"Corretora",kind:.income,description:"Dividendo",quantity:1,amount:100000))
        var future=CashEntry();future.amount=20000;future.date=now.addingTimeInterval(86400);p.wealthState.entries=[future]
        p.journeyState.receipts=[.init(id:"entry:"+future.id.uuidString,nature:.passive,assetID:"position:fii")]
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.family,now:now).paperMonthly,1150)
    }
    func testMonthlyEstimateAndMaintenanceCostsDoNotDuplicateFinancialProjectionIncome() {
        var p=base();var cost=CashEntry();cost.propertyID=p.wealthState.properties[0].id;cost.amount=1200;cost.annual=true;cost.recurring=true;cost.isExpense=true;cost.date=now.addingTimeInterval(-1);p.wealthState.entries=[cost]
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.family,now:now).monthlyNet,4050)
        XCTAssertEqual(PassiveIncomeEngine.externalMonthly(p,at:now),2900)
        var financial=CashEntry();financial.amount=500;financial.recurring=true;financial.date=now.addingTimeInterval(-1);p.wealthState.entries.append(financial)
        p.journeyState.receipts.append(.init(id:"entry:"+financial.id.uuidString,nature:.passive,assetID:"position:fii"))
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.family,now:now).paperMonthly,750)
        XCTAssertEqual(PassiveIncomeEngine.externalMonthly(p,at:now),2900)
        p.wealthState.properties[0].purpose="Moradia"
        XCTAssertEqual(PassiveIncomeEngine.externalMonthly(p,at:now),0)
    }
    func testRedemptionInterestDoesNotMakeAccumulatingCDBARecurringProducer() {
        var p=base();p.movements.append(.init(date:now.addingTimeInterval(-60*86400),symbol:"CDB-1",institution:"Manual",kind:.income,description:"Rendimento no resgate",quantity:1,amount:15000))
        let result=PassiveIncomeEngine.overview(p,scope:.family,now:now)
        XCTAssertEqual(result.assets.first{$0.id=="position:cdb"}?.asset.purpose,.accumulates)
        XCTAssertEqual(result.paperMonthly,1150);XCTAssertEqual(result.productiveValue,650000)
        p.journeyState.assets.append(.init(id:"position:cdb",purpose:.distributes,participatesInPlan:true))
        XCTAssertEqual(PassiveIncomeEngine.overview(p,scope:.family,now:now).productiveValue,850000)
    }
    func testB3CouponsAndOtherDistributionsAreIncomeButDebitsForecastsAndPrincipalAreNot()throws {
        let headers=["Produto","Instituição","Movimentação","Entrada/Saída","Data","Quantidade","Valor da operação"]
        let rows=[["TEST3","Banco","Pagamento de Juros","Crédito","25/11/2026","1","300"],
                  ["TEST3","Banco","Remuneração de empréstimo de ativos","Entrada","25/11/2026","1","20"],
                  ["TEST3","Banco","Juros sobre empréstimo","Saída","25/11/2026","1","50"],
                  ["TEST3","Banco","Dividendo provisionado","Entrada","25/11/2026","1","1000"],
                  ["TEST3","Banco","Amortização","Entrada","25/11/2026","1","900"]]
        let preview=try B3Importer.parse(sheets:[.init(name:"Movimentação",rows:[headers]+rows)],filename:"cash.csv",fingerprint:"cash",asOf:now)
        XCTAssertEqual(preview.movements.filter(IncomeEngine.isIncome).compactMap(\.amount).reduce(0,+),320)
        XCTAssertEqual(preview.movements.count,5)
        var portfolio=Portfolio();portfolio.movements=[.init(date:now,symbol:"TEST3",institution:"Banco",kind:.income,description:"Dividendo provisionado",quantity:1,amount:1000)]
        XCTAssertEqual(IncomeEngine.actual(portfolio,month:now),0)
    }
    func testNonProducingUnknownAssetDoesNotHideYieldOfKnownProductiveItems() {
        var p=base();p.positions.append(.init(id:"unknown",symbol:"DEMO3",name:"Crescimento",assetClass:.brazilStocks,quantity:1,marketValue:999999))
        let result=PassiveIncomeEngine.overview(p,scope:.family,now:now)
        XCTAssertEqual(result.productiveValue,650000);XCTAssertNotNil(result.monthlyRate);XCTAssertTrue(result.isPartial)
    }
}
