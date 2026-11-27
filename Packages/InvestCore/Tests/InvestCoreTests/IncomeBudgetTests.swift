import XCTest
@testable import InvestCore

final class IncomeBudgetTests:XCTestCase {
    let now=B3Importer.parseDate("26/11/2026")!
    func testBudgetAndDependentsFormOneTotalAndAnnualInputsAreMonthly() {
        var rent=BudgetItem();rent.name="Moradia";rent.monthlyCost=2000
        var travel=BudgetItem();travel.name="Viagens";travel.annualAmount=12000;travel.monthlyCost=1000
        var child=Dependent();child.monthlyCost=600;child.supportUntilAge=100
        XCTAssertEqual(IncomeBudgetEngine.total(budget:[rent,travel],dependents:[child],at:now),3600)
        let prepared=IncomeBudgetEngine.preparedBudget([rent,travel])
        XCTAssertEqual(IncomeBudgetEngine.total(budget:prepared,dependents:[child],at:now),3600)
        XCTAssertEqual(IncomeBudgetEngine.preparedBudget(prepared).count,prepared.count)
    }
    func testDependentBreakdownReplacesAggregateAndLegacyDataArePreserved()throws {
        var child=Dependent();child.name="Filho";child.monthlyCost=700;child.supportUntilAge=100
        var school=BudgetItem();school.name="Escola";school.monthlyCost=1000
        var health=BudgetItem();health.name="Saúde";health.monthlyCost=300
        child.budget=[school,health]
        XCTAssertEqual(IncomeBudgetEngine.dependentMonthly(child),1300)
        XCTAssertEqual(IncomeBudgetEngine.total(budget:[],dependents:[child]),1300)
        let saved=try JSONDecoder().decode(Dependent.self,from:FamilyCodec.encode(child));XCTAssertEqual(saved.budget?.count,2)
        child.budget=nil
        XCTAssertEqual(IncomeBudgetEngine.dependentMonthly(IncomeBudgetEngine.preparedChild(child)),700)
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:FamilyCodec.encode(child)) as? [String:Any]);json.removeValue(forKey:"budget");json.removeValue(forKey:"birthDateConfirmed")
        XCTAssertNil(try JSONDecoder().decode(Dependent.self,from:JSONSerialization.data(withJSONObject:json)).budget)
    }
    func testBudgetChangesDoNotChangeProjectionUntilDesiredIncomeChanges()throws {
        var p=Portfolio(),plan=LifePlan();plan.confirmed=true;plan.birthDate=B3Importer.parseDate("01/01/1986")!;plan.targetAge=60;p.wealthState.plan=plan
        p.availableCash=0;p.cashConfirmedAt=now
        let before=try XCTUnwrap(JourneyProjectionEngine.project(p,now:now,estimateDate:false))
        let fingerprint=JourneyProjectionEngine.fingerprint(p)
        var child=Dependent();child.monthlyCost=9999;plan.dependents=[child];var cost=BudgetItem();cost.monthlyCost=10000;plan.budget=[cost];p.wealthState.plan=plan
        let after=try XCTUnwrap(JourneyProjectionEngine.project(p,now:now,estimateDate:false))
        XCTAssertEqual(after.requiredAtGoal,before.requiredAtGoal);XCTAssertEqual(JourneyProjectionEngine.fingerprint(p),fingerprint)
        plan.monthlyGoal=IncomeBudgetEngine.total(budget:plan.budget,dependents:plan.dependents,at:now);p.wealthState.plan=plan
        XCTAssertGreaterThan(try XCTUnwrap(JourneyProjectionEngine.project(p,now:now,estimateDate:false)).requiredAtGoal,before.requiredAtGoal)
    }
    func testRentalContractReducesCapitalNeedOnceAndFinancialDistributionsAreNotAddedAgain()throws {
        var p=Portfolio(),plan=LifePlan();plan.confirmed=true;plan.birthDate=B3Importer.parseDate("01/01/1986")!;plan.targetAge=60;p.wealthState.plan=plan
        p.positions=[.init(id:"f",symbol:"DEMO11",name:"FII",assetClass:.realEstate,quantity:1,marketValue:100000)]
        let before=try XCTUnwrap(JourneyProjectionEngine.project(p,now:now,estimateDate:false))
        var home=PropertyAsset();home.value=500000;home.rentalAmount=2000;p.wealthState.properties=[home]
        let withRent=try XCTUnwrap(JourneyProjectionEngine.project(p,now:now,estimateDate:false))
        XCTAssertLessThan(withRent.requiredAtGoal,before.requiredAtGoal);XCTAssertEqual(withRent.capitalNow,before.capitalNow)
        var dividend=CashEntry();dividend.amount=1000;dividend.recurring=true;dividend.date=now;p.wealthState.entries=[dividend];p.journeyState.receipts=[.init(id:"entry:"+dividend.id.uuidString,nature:.passive,assetID:"position:f")]
        XCTAssertEqual(try XCTUnwrap(JourneyProjectionEngine.project(p,now:now,estimateDate:false)).requiredAtGoal,withRent.requiredAtGoal)
    }
}
