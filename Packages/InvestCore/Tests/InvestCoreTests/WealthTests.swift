import XCTest
@testable import InvestCore
final class WealthTests: XCTestCase {
    func testWeightedCostAfterSaleAndNewPurchase() {
        let start=Date(timeIntervalSince1970:1700000000)
        func row(_ kind:MovementKind,_ q:Decimal,_ amount:Decimal,_ day:Int)->Movement { .init(date:start.addingTimeInterval(Double(day)*86400),symbol:"TEST3",institution:"A",kind:kind,description:kind.title,quantity:q,amount:amount) }
        let result=CostBasisEngine.calculate(symbol:"TEST3",movements:[row(.buy,100,1000,0),row(.buy,100,2000,1),row(.sell,50,1000,2),row(.buy,100,3000,3)])
        XCTAssertEqual(result.quantity,250);XCTAssertEqual(result.cost,5250);XCTAssertEqual(result.average,21)
    }
    func testNegativeEquityAndCostsDoNotCreateIncome() {
        var p=Portfolio();var w=WealthState();var home=PropertyAsset();home.value=500000;home.ownership=50;w.properties=[home]
        var loan=Liability();loan.balance=300000;loan.propertyID=home.id;w.liabilities=[loan]
        var cost=CashEntry();cost.amount=1200;cost.isExpense=true;cost.received=true;cost.recurring=true;cost.annual=true;w.entries=[cost];p.wealthState=w
        XCTAssertEqual(p.netWorth,-50000);XCTAssertEqual(IncomeEngine.actual(p,month:Date()),0);XCTAssertEqual(IncomeEngine.actual(p,month:Date(),expenses:true),1200);XCTAssertEqual(IncomeEngine.recurring(p),-100)
    }
    func testProjectionRequiresConfirmationAndZeroReturnIsFinite() {
        var plan=LifePlan();XCTAssertNil(GoalProjectionEngine.project(plan,capital:10000,recurring:0))
        plan.confirmed=true;plan.realReturn=0;plan.withdrawals=true
        let p=GoalProjectionEngine.project(plan,capital:10000,recurring:0)
        XCTAssertNotNil(p);XCTAssertTrue(p!.projected.isFinite);XCTAssertGreaterThan(p!.required,0)
        plan.realReturn = -100;XCTAssertNil(GoalProjectionEngine.project(plan,capital:0,recurring:0))
    }
    func testDietzDoesNotMistakeDepositsForGains() {
        XCTAssertEqual(BenchmarkEngine.dietz(start:100,end:200,flows:[(100,0.5)]),0)
        XCTAssertEqual(BenchmarkEngine.dietz(start:100,end:50,flows:[(-50,0.5)]),0)
        XCTAssertNil(BenchmarkEngine.dietz(start:0,end:100,flows:[]))
        XCTAssertEqual(BenchmarkEngine.compound([10,10]),Decimal(string:"0.21"))
    }
    func testJournalUndoPreservesIndependentAssetsAndConflictsSafely() throws {
        var p=Portfolio();let position=Position(symbol:"TEST3",name:"Exemplo",assetClass:.brazilStocks,quantity:100,marketValue:1000)
        let preview=ImportPreview(fingerprint:"file1",filename:"teste.csv",positions:[position],movements:[],warnings:[],sheets:[],asOf:Date(),isPosition:true)
        p=try ImportJournal.apply(preview,to:p);var w=p.wealthState;w.properties=[PropertyAsset()];p.wealthState=w
        let id=p.wealthState.journal[0].id
        let undone=try ImportJournal.undo(id,in:p)
        XCTAssertTrue(undone.positions.isEmpty);XCTAssertEqual(undone.wealthState.properties.count,1);XCTAssertTrue(undone.wealthState.journal[0].undone)
        p.positions[0].marketValue=2000
        XCTAssertThrowsError(try ImportJournal.undo(id,in:p));XCTAssertEqual(p.positions[0].marketValue,2000)
    }
    func testSchemaTwoWithoutNewFieldsDecodes() throws {
        let encoder=JSONEncoder();var p=Portfolio();p.schemaVersion=2
        let object=try JSONSerialization.jsonObject(with:encoder.encode(p)) as! [String:Any]
        XCTAssertNil(object["wealth"])
        let decoded=try JSONDecoder().decode(Portfolio.self,from:JSONSerialization.data(withJSONObject:object))
        XCTAssertEqual(decoded.schemaVersion,2);XCTAssertTrue(decoded.wealthState.properties.isEmpty)
    }
    func testSplitPreservesCostAndTransferDoesNotBuy() {
        var p=Portfolio();p.positions=[Position(symbol:"TEST3",name:"T",assetClass:.brazilStocks,quantity:200,marketValue:2000)]
        var open=CostEvent();open.kind = .opening;open.symbol="TEST3";open.quantity=100;open.amount=1000;open.date=Date(timeIntervalSince1970:1)
        var split=CostEvent();split.kind = .split;split.symbol="TEST3";split.quantity=2;split.date=Date(timeIntervalSince1970:2)
        var transfer=CostEvent();transfer.kind = .transfer;transfer.symbol="TEST3";transfer.quantity=200;transfer.date=Date(timeIntervalSince1970:3)
        var w=WealthState();w.costEvents=[open,split,transfer];p.wealthState=w
        XCTAssertEqual(CostBasisEngine.reconciled(symbol:"TEST3",portfolio:p).average,5)
    }
    func testDependentsAssistIncomeEstimateWithoutAddingToConfirmedGoal() {
        var plan=LifePlan();plan.confirmed=true
        var child=Dependent();child.monthlyCost=100;child.supportUntilAge=100
        var phase=DependentPhase();phase.startAge=0;phase.endAge=100;phase.monthlyCost=500
        child.phases=[phase];plan.dependents=[child]
        let withChild=GoalProjectionEngine.project(plan,capital:0,recurring:0)!
        plan.dependents=[]
        let withoutChild=GoalProjectionEngine.project(plan,capital:0,recurring:0)!
        XCTAssertEqual(withChild.required,withoutChild.required)
        XCTAssertEqual(IncomeBudgetEngine.total(budget:[],dependents:[child]),500)
        child.phases.append(phase);plan.dependents=[child]
        XCTAssertEqual(GoalProjectionEngine.project(plan,capital:0,recurring:0)?.required,withoutChild.required)
    }
    func testUndoRetainsSharedMovementFromIndependentBatch() throws {
        let m=Movement(date:Date(),symbol:"TEST3",institution:"A",kind:.buy,description:"Compra",quantity:1,amount:10)
        func preview(_ id:String)->ImportPreview { .init(fingerprint:id,filename:id,positions:[],movements:[m],warnings:[],sheets:[],asOf:Date(),isPosition:false) }
        var p=try ImportJournal.apply(preview("a"),to:Portfolio())
        p=try ImportJournal.apply(preview("b"),to:p)
        let undone=try ImportJournal.undo(p.wealthState.journal[0].id,in:p)
        XCTAssertEqual(undone.movements.count,1)
        XCTAssertEqual(undone.imports.map(\.id),["b"])
        let allUndone=try ImportJournal.undo(undone.wealthState.journal[1].id,in:undone)
        XCTAssertTrue(allUndone.movements.isEmpty)
    }

}
