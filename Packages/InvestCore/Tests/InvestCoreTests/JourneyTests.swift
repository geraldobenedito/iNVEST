import XCTest
@testable import InvestCore

final class JourneyTests:XCTestCase {
    let c=JourneyEngine.calendar
    var now:Date {c.date(from:DateComponents(year:2026,month:11,day:25,hour:12))!}
    func solo()->Portfolio {
        var p=Portfolio(),plan=LifePlan()
        plan.birthDate=c.date(from:DateComponents(year:1990,month:1,day:1))!
        plan.targetAge=50;plan.finalAge=90;plan.monthlyGoal=5000;plan.monthlyContribution=1000;plan.confirmed=true
        p.wealthState.plan=plan;p.availableCash=0;p.cashConfirmedAt=now
        p.positions=[.init(id:"p",symbol:"TEST3",name:"Teste",institution:"Banco",assetClass:.brazilStocks,quantity:100,marketValue:100000,asOf:now)]
        return p
    }
    func family() throws -> Portfolio {
        var a=FamilyPerson(id:"a",name:"Ana",cloudUserID:"a");a.birthDate=c.date(from:DateComponents(year:1990,month:1,day:1));a.targetAge=50;a.finalAge=90;a.monthlyContribution=1000
        var b=FamilyPerson(id:"b",name:"Bruno",cloudUserID:"b");b.birthDate=c.date(from:DateComponents(year:1985,month:1,day:1));b.targetAge=55;b.finalAge=90;b.monthlyContribution=2000
        var p=try FamilyImport.activate(solo(),metadata:.init(id:"f",name:"Família",principal:a),personID:"a");p.family?.people.append(b)
        p.familyCash=(p.familyCash ?? [])+[.init(personID:"b",amount:0,confirmedAt:now)]
        return p
    }
    func dividend(_ id:String="d",amount:Decimal?=100,date:Date?=nil)->Movement {.init(id:id,date:date ?? now,symbol:"TEST3",institution:"Banco",kind:.income,description:"Dividendo",quantity:100,amount:amount)}
    func testCurrentProgressDoesNotCountFutureContributionsAsBuilt() throws {
        var p=solo();p.wealthState.plan?.monthlyContribution=100000
        let report=try XCTUnwrap(JourneyProjectionEngine.project(p,now:now))
        XCTAssertEqual(report.capitalNow,100000)
        XCTAssertEqual(report.progress,100000/report.requiredAtGoal,accuracy:0.000001)
        XCTAssertGreaterThan(report.projectedAtGoal,report.requiredAtGoal)
        XCTAssertLessThan(report.progress,0.1)
        XCTAssertEqual(report.gapNow,report.requiredAtGoal-100000,accuracy:0.001)
    }
    func testCashMustBeExplicitlyIncludedAndPropertiesNeverLiquidated() throws {
        var p=solo();p.availableCash=30000
        var property=PropertyAsset();property.value=500000;property.purpose="Aluguel";p.wealthState.properties=[property]
        XCTAssertEqual(try XCTUnwrap(JourneyProjectionEngine.project(p,now:now)).capitalNow,100000)
        p.journeyState.assets=[.init(id:"cash:solo",purpose:.accumulates,participatesInPlan:true)]
        XCTAssertEqual(try XCTUnwrap(JourneyProjectionEngine.project(p,now:now)).capitalNow,130000)
        XCTAssertEqual(JourneyEngine.assets(p).knownGross,630000)
    }
    func testProjectedIncomeTracksRentalTermAndCapitalShortfall() throws {
        var portfolio = solo()
        portfolio.wealthState.plan?.monthlyContribution = 0
        var property = PropertyAsset()
        property.rentalAmount = 1800
        property.leaseEnd = c.date(byAdding: .month, value: 2, to: now)
        portfolio.wealthState.properties = [property]
        var cost = CashEntry()
        cost.date = now
        cost.amount = 300
        cost.isExpense = true
        cost.recurring = true
        cost.propertyID = property.id
        portfolio.wealthState.entries = [cost]

        let report = try XCTUnwrap(JourneyProjectionEngine.project(portfolio, now: now, estimateDate: false))
        let first = try XCTUnwrap(report.monthlyPoints.first)
        XCTAssertEqual(report.externalMonthlyIncome[first.date], 1500)
        XCTAssertEqual(report.estimatedMonthlyIncome(at: first), Decimal(first.incomeCapacity) + 1500)
        let afterLease = try XCTUnwrap(report.monthlyPoints.first { $0.date > property.leaseEnd! })
        XCTAssertEqual(report.externalMonthlyIncome[afterLease.date], -300)
        XCTAssertEqual(report.estimatedMonthlyIncome(at: afterLease), max(0, Decimal(afterLease.incomeCapacity) - 300))

        let shortfall = try XCTUnwrap(report.firstCapitalShortfall)
        XCTAssertGreaterThan(shortfall, report.desiredDate)
        let exhausted = try XCTUnwrap(report.monthlyPoints.first { $0.date == shortfall })
        XCTAssertLessThan(exhausted.capital, 0)
        XCTAssertEqual(report.estimatedMonthlyIncome(at: exhausted), 0)
        XCTAssertFalse(report.feasible)
    }
    func testGrossDenominatorStaysValidWithDebtAndMissingCashIsPartial() {
        var p=solo();p.availableCash=nil
        var debt=Liability();debt.balance=200000;p.wealthState.liabilities=[debt]
        p.journeyState.assets=[.init(id:"position:p",purpose:.distributes,participatesInPlan:true)]
        let result=JourneyEngine.assets(p)
        XCTAssertEqual(result.knownNet,-100000);XCTAssertEqual(result.percent(.distributes),100);XCTAssertTrue(result.isPartial)
    }
    func testCoverageNotMissingMonthsControlsZeroAndInvalidatesAfterChanges() {
        var p=solo();let start=JourneyEngine.monthStart(now)
        XCTAssertFalse(JourneyEngine.income(p,scope:.family,now:now).monthComplete)
        p.journeyState.coverage=[.init(ownerID:nil,from:start,through:now,digest:JourneyEngine.receiptDigest(p,from:start,through:now))]
        XCTAssertTrue(JourneyEngine.income(p,scope:.family,now:now).monthComplete)
        p.movements=[dividend()]
        XCTAssertFalse(JourneyEngine.income(p,scope:.family,now:now).monthComplete)
        p.movements=[]
        XCTAssertTrue(JourneyEngine.income(p,scope:.family,now:now).monthComplete)
    }
    func testIncomeSeparatesSalaryPrincipalForecastAndDoesNotAnnualizeMonth() {
        var p=solo();p.movements=[dividend(),.init(id:"principal",date:now,symbol:"TEST3",institution:"Banco",kind:.income,description:"Amortização",quantity:1,amount:300)]
        var salary=CashEntry();salary.amount=9000;salary.received=true;salary.date=now
        var forecast=CashEntry();forecast.amount=400;forecast.date=now;forecast.propertyID=UUID()
        p.wealthState.entries=[salary,forecast]
        p.journeyState.receipts=[.init(id:"entry:"+salary.id.uuidString,nature:.active,assetID:nil)]
        let report=JourneyEngine.income(p,scope:.family,now:now)
        XCTAssertEqual(report.month,100);XCTAssertEqual(report.trailing12,0);XCTAssertNil(report.monthRate);XCTAssertNil(report.annualRate)
        XCTAssertEqual(JourneyEngine.receipts(p).first{$0.id=="movement:principal"}?.nature,.capital)
    }
    func testRealizedIncomeHistoryUsesRollingMonthsAndAnnualNetAmounts() {
        let current = JourneyEngine.monthStart(now)
        let previous = c.date(byAdding: .month, value: -1, to: current)!
        let older = c.date(byAdding: .month, value: -13, to: current)!
        let future = c.date(byAdding: .month, value: 1, to: current)!
        func item(_ date: Date, _ value: Decimal?, expense: Bool = false,
                  received: Bool = true, nature: ReceiptNature = .passive) -> IncomeReceipt {
            .init(id: UUID().uuidString, name: "Teste", detail: "", date: date, amount: value,
                  nature: nature, assetID: nil, isExpense: expense, received: received, recurring: false, ownerIDs: [])
        }
        let rows = [item(current, 100), item(current, 40, expense: true), item(current, 99, received: false),
                    item(current, 900, nature: .active), item(previous, 25, expense: true),
                    item(older, 45), item(future, 80), item(current, nil)]
        let monthly = JourneyEngine.realizedIncomeHistory(rows, yearly: false, now: now)
        let yearly = JourneyEngine.realizedIncomeHistory(rows, yearly: true, now: now)
        XCTAssertEqual(monthly.count, 12)
        XCTAssertEqual(monthly.last?.start, current)
        XCTAssertEqual(monthly.compactMap(\.net), [-25, 60])
        XCTAssertEqual(yearly.compactMap(\.net).reduce(0, +), 80)
    }
    func testRentHistorySeparatesContractEstimateFromReceivedRentAndYearTotals() {
        var property = PropertyAsset()
        property.rentalAmount = 1000
        property.ownership = 50
        property.leaseStart = c.date(from: DateComponents(year: 2026, month: 9, day: 20))
        property.leaseEnd = c.date(from: DateComponents(year: 2026, month: 10, day: 4))
        property.occupied = false
        var portfolio = solo()
        portfolio.wealthState.properties = [property]
        var rent = CashEntry()
        rent.amount = 700
        rent.date = c.date(from: DateComponents(year: 2026, month: 10, day: 3))!
        rent.received = true
        rent.propertyID = property.id
        portfolio.wealthState.entries = [rent]
        portfolio.movements = [dividend("october", amount: 80, date: rent.date)]
        let estimates = JourneyEngine.contractRentByMonth([property], now: now)
        XCTAssertEqual(estimates.count, 2)
        XCTAssertEqual(estimates.values.reduce(0, +), 1000)
        let receipts = JourneyEngine.receipts(portfolio)
        let october = JourneyEngine.realizedIncomeHistory(receipts, yearly: false, now: now, contractRent: estimates)
            .first { $0.start == JourneyEngine.monthStart(rent.date) }
        XCTAssertEqual(october?.rentEstimate, 500)
        XCTAssertEqual(october?.rentReceived, 700)
        XCTAssertEqual(october?.otherNet, 80)
        XCTAssertEqual(october?.net, 780)
        let year = JourneyEngine.realizedIncomeHistory(receipts, yearly: true, now: now, contractRent: estimates).last
        XCTAssertEqual(year?.rentEstimate, 1000)
        XCTAssertEqual(year?.net, 780)
        var secondProperty = property
        secondProperty.id = UUID()
        let remaining = JourneyEngine.contractRentByMonth([property, secondProperty], now: now, replacingWith: receipts)
        XCTAssertEqual(remaining[JourneyEngine.monthStart(rent.date)], 500)
        XCTAssertEqual(remaining.values.reduce(0, +), 1500)
        let stacked = JourneyEngine.realizedIncomeHistory(receipts, yearly: true, now: now, contractRent: remaining).last
        XCTAssertEqual(stacked?.net, 780)
        XCTAssertEqual(stacked?.rentEstimate, 1500)
        property.leaseStart = nil
        XCTAssertTrue(JourneyEngine.contractRentByMonth([property], now: now).isEmpty)
    }
    func testCurrentRateNeedsClassificationsCoverageAndUnambiguousAsset() {
        var p=solo();p.movements=[dividend()]
        p.journeyState.assets=[.init(id:"position:p",purpose:.distributes,participatesInPlan:true)]
        let start=JourneyEngine.monthStart(now)
        p.journeyState.coverage=[.init(ownerID:nil,from:start,through:now,digest:JourneyEngine.receiptDigest(p,from:start,through:now))]
        XCTAssertEqual(JourneyEngine.income(p,scope:.family,now:now).monthRate,Decimal(string:"0.1"))
        var duplicate=p.positions[0];duplicate.id="duplicate";p.positions.append(duplicate)
        XCTAssertNil(JourneyEngine.receipts(p).first?.assetID)
        XCTAssertNil(JourneyEngine.income(p,scope:.family,now:now).monthRate)
    }
    func testTrailingWindowExcludesCurrentMonthAndIncludesTwelveCompletedMonths() {
        var p=solo();let start=JourneyEngine.monthStart(now)
        p.movements=[dividend("current",amount:500),dividend("previous",amount:200,date:c.date(byAdding:.day,value:-1,to:start)),dividend("old",amount:300,date:c.date(byAdding:.month,value:-13,to:start))]
        let report=JourneyEngine.income(p,scope:.family,now:now)
        XCTAssertEqual(report.month,500);XCTAssertEqual(report.trailing12,200)
    }
    func testConfirmedFlowsSeparateTransfersAndDoNotAlterWealth() {
        var p=solo();p.journeyState.contributions=[.init(ownerID:nil,date:now,amount:1000,kind:.deposit),.init(ownerID:nil,date:now,amount:200,kind:.withdrawal),.init(ownerID:nil,date:now,amount:5000,kind:.familyTransfer)]
        XCTAssertEqual(JourneyEngine.netContributions(p,from:JourneyEngine.monthStart(now),to:now),800)
        XCTAssertEqual(JourneyEngine.assets(p).knownNet,100000)
    }
    func testBaselinePersistsAcrossImportButChangesWithPlan() throws {
        let before=Portfolio();var p=solo()
        JourneyProjectionEngine.recordBaselineIfNeeded(before:before,after:&p,now:now)
        let initial=try XCTUnwrap(p.journeyState.baselines.first)
        var imported=p;imported.positions[0].marketValue=200000
        JourneyProjectionEngine.recordBaselineIfNeeded(before:p,after:&imported,now:now.addingTimeInterval(10))
        XCTAssertEqual(imported.journeyState.baselines.count,1);XCTAssertEqual(imported.journeyState.baselines[0].referenceCapital,initial.referenceCapital)
        var changed=imported;changed.wealthState.plan?.monthlyGoal=6000
        JourneyProjectionEngine.recordBaselineIfNeeded(before:imported,after:&changed,now:now.addingTimeInterval(20))
        XCTAssertEqual(changed.journeyState.baselines.count,2)
    }
    func testFamilyScopeKeepsOneGoalAndFiltersFlowsAndRecovery() throws {
        var p=try family();p.journeyState.contributions=[.init(ownerID:"a",date:now,amount:1000,kind:.deposit),.init(ownerID:"b",date:now,amount:2000,kind:.deposit)]
        let family=JourneyEngine.dashboard(p,scope:.family,now:now),person=JourneyEngine.dashboard(p,scope:.person("b"),now:now)
        XCTAssertEqual(family.projection?.capitalNow,person.projection?.capitalNow)
        XCTAssertEqual(family.projection?.requiredAtGoal,person.projection?.requiredAtGoal)
        XCTAssertEqual(family.monthContribution,3000);XCTAssertEqual(person.monthContribution,3000)
        XCTAssertEqual(FamilyLedger.projection(p,personID:"b").journeyState.contributions.count,1)
        let recovered=FamilyLedger.recovery(p,personID:"b")
        XCTAssertEqual(recovered.journeyState.contributions.count,1);XCTAssertNil(recovered.journeyState.contributions[0].ownerID);XCTAssertNil(recovered.wealthState.plan)
        let rows=try FamilyLedger.entities(p);XCTAssertEqual(try FamilyLedger.entities(FamilyLedger.portfolio(rows)),rows)
    }
    func testFamilyPoliciesAndFlowsSurviveNamespacingAndConcurrentEdits() throws {
        var solo=solo();solo.journeyState.assets=[.init(id:"position:p",purpose:.accumulates,participatesInPlan:true)];solo.journeyState.contributions=[.init(ownerID:nil,date:now,amount:100,kind:.deposit)]
        var p=try family();p=try FamilyImport.mergeIndividual(solo,into:p,personID:"a")
        XCTAssertEqual(p.journeyState.assets.first?.id,"position:owner-a-p");XCTAssertEqual(p.journeyState.contributions.first?.ownerID,"a")
        let rows=try FamilyLedger.entities(p);var changed=p;changed.journeyState.assets[0].purpose = .distributes
        let op=FamilyOperation(before:rows,after:try FamilyLedger.entities(changed),actorID:"a",label:"Classificar")
        p.family?.people[1].name="B"
        let merged=try FamilyLedger.portfolio(op.applying(to:FamilyLedger.entities(p)))
        XCTAssertEqual(merged.journeyState.assets[0].purpose,.distributes);XCTAssertEqual(merged.family?.people[1].name,"B")
    }
    func testLegacyPortfolioWithoutJourneyDecodesAndRemainsLossless() throws {
        var p=solo();p.schemaVersion=4
        let data=try JSONEncoder().encode(p),decoded=try JSONDecoder().decode(Portfolio.self,from:data)
        XCTAssertNil(decoded.journey);XCTAssertEqual(decoded.positions,p.positions)
        XCTAssertEqual(decoded.schemaVersion,4)
    }
    func testUndoImportInvalidatesCoverageAndPreservesIndependentContribution() throws {
        let preview=ImportPreview(fingerprint:"income",filename:"B3.csv",positions:[],movements:[dividend()],warnings:[],sheets:[],asOf:now,isPosition:false)
        var p=try ImportJournal.apply(preview,to:solo())
        let start=JourneyEngine.monthStart(now)
        p.journeyState.coverage=[.init(ownerID:nil,from:start,through:now,digest:JourneyEngine.receiptDigest(p,from:start,through:now))]
        p.journeyState.contributions=[.init(ownerID:nil,date:now,amount:500,kind:.deposit,sourceMovementID:"d")]
        XCTAssertTrue(JourneyEngine.coverage(p,scope:.family,from:start,through:now))
        let undone=try ImportJournal.undo(p.wealthState.journal[0].id,in:p)
        XCTAssertTrue(undone.movements.isEmpty)
        XCTAssertEqual(undone.journeyState.contributions[0].amount,500)
        XCTAssertFalse(JourneyEngine.coverage(undone,scope:.family,from:start,through:now))
    }
    func testFamilyDoesNotMatchSameTickerToOtherOwnersAsset() throws {
        var p=try family();p.movements=[dividend()]
        p.family?.assignments["movement:d"]=[.init("b",100)]
        XCTAssertNil(JourneyEngine.receipts(p).first?.assetID)
        p.journeyState.receipts=[.init(id:"movement:d",nature:.passive,assetID:"position:owner-a-p")]
        XCTAssertNil(JourneyEngine.receipts(p).first?.assetID)
    }
    func testConsumptionOfPrincipalNeedsLessCapitalAndInvalidInputsAreRejected() throws {
        let p=solo();var consumption=p;consumption.wealthState.plan?.withdrawals=true
        let preserved=try XCTUnwrap(JourneyProjectionEngine.project(p,now:now,estimateDate:false))
        let consumed=try XCTUnwrap(JourneyProjectionEngine.project(consumption,now:now,estimateDate:false))
        XCTAssertLessThan(consumed.requiredAtGoal,preserved.requiredAtGoal)
        consumption.wealthState.plan?.realReturn = -100
        XCTAssertNil(JourneyProjectionEngine.project(consumption,now:now))
        var invalid=JourneyState();invalid.contributions=[.init(ownerID:nil,date:now,amount:-1,kind:.deposit)]
        XCTAssertThrowsError(try invalid.validate(family:nil))
    }

}
