import XCTest
@testable import InvestCore

final class IncomeAssetBreakdownTests:XCTestCase {
    let now=B3Importer.parseDate("26/11/2026")!
    func row(_ id:String,kind:IncomeAssetKind,value:Decimal?,income:Decimal?,partial:Bool=false,joint:Bool=false)->PassiveAsset {
        .init(asset:.init(id:id,name:id,value:value,asOf:now,purpose:.distributes,isSuggested:false,participatesInPlan:true,isFinancial:kind != .properties,isCash:false),monthlyIncome:income,method:"Dados fictícios",isJoint:joint,ownership:"",kind:kind,incomeIsPartial:partial)
    }
    func testKindsSeparateListedRealEstateFromPhysicalProperties() {
        var p=Portfolio();p.availableCash=0;p.cashConfirmedAt=now
        p.positions=[.init(id:"stock",symbol:"TEST3",name:"Ação",assetClass:.brazilStocks,quantity:1,marketValue:100,asOf:now),.init(id:"fii",symbol:"DEMO11",name:"FII",assetClass:.realEstate,quantity:1,marketValue:200,asOf:now),.init(id:"bond",symbol:"NTN-F",name:"Tesouro com juros",assetClass:.fixedIncome,quantity:1,marketValue:300,asOf:now),.init(id:"international",symbol:"ACN",name:"Accenture",assetClass:.global,quantity:1,marketValue:400,asOf:now),.init(id:"fund",symbol:"FUNDO FIM",name:"Fundo",assetClass:.other,quantity:1,marketValue:500,asOf:now)]
        var house=PropertyAsset();house.name="Imóvel";house.value=1000;house.rentalAmount=20;p.wealthState.properties=[house]
        let rows=PassiveIncomeEngine.overview(p,scope:.family,now:now).assets
        for (id,kind) in [("stock",IncomeAssetKind.stocks),("fii",.fiis),("bond",.fixedIncome),("international",.international),("fund",.funds)] {XCTAssertEqual(rows.first{$0.id=="position:"+id}?.kind,kind)}
        XCTAssertEqual(rows.first{$0.id.hasPrefix("property:")}?.kind,.properties)
        XCTAssertEqual(rows.first{$0.id.hasPrefix("cash:")}?.kind,.other)
    }
    func testGroupingSeparatesWealthAndIncomeSharesAndPreservesExactTotals()throws {
        let rows=[row("a",kind:.stocks,value:10000,income:100),row("b",kind:.fiis,value:20000,income:300),row("c",kind:.properties,value:70000,income:600),row("d",kind:.fiis,value:0,income:0)]
        let data=IncomeAssetBreakdownEngine.build(rows)
        XCTAssertEqual(data.count,4);XCTAssertEqual(data.knownValue,100000);XCTAssertEqual(data.monthlyIncome,1000)
        let fii=try XCTUnwrap(data.groups.first{$0.kind == .fiis})
        XCTAssertEqual(fii.rows.count,2);XCTAssertEqual(data.valueShare(fii),20);XCTAssertEqual(data.incomeShare(fii),30)
        XCTAssertEqual(data.groups.map(\.kind),[.stocks,.fiis,.properties])
    }
    func testUnknownValuesAndIncomeRemainUnknownRatherThanZero()throws {
        let data=IncomeAssetBreakdownEngine.build([row("a",kind:.stocks,value:nil,income:nil),row("b",kind:.fiis,value:100,income:5,partial:true)])
        let unknown=try XCTUnwrap(data.groups.first{$0.kind == .stocks})
        XCTAssertFalse(unknown.hasKnownValue);XCTAssertEqual(unknown.unvaluedCount,1);XCTAssertNil(unknown.monthlyIncome)
        XCTAssertNil(data.valueShare(unknown));XCTAssertNil(data.incomeShare(unknown));XCTAssertTrue(data.incomeIsPartial)
        XCTAssertEqual(data.knownValue,100);XCTAssertEqual(data.monthlyIncome,5)
        let empty=IncomeAssetBreakdownEngine.build([]);XCTAssertNil(empty.monthlyIncome);XCTAssertTrue(empty.groups.isEmpty)
        let zero=IncomeAssetBreakdownEngine.build([row("zero",kind:.stocks,value:0,income:0)]);XCTAssertEqual(zero.monthlyIncome,0);XCTAssertNil(zero.valueShare(zero.groups[0]));XCTAssertNil(zero.incomeShare(zero.groups[0]))
    }
    func testNonDistributingAssetsDoNotDiluteIncomeShareOrCreateMissingIncome() {
        var accumulation=row("cdb",kind:.fixedIncome,value:100000,income:nil);accumulation.asset.purpose = .accumulates
        let data=IncomeAssetBreakdownEngine.build([accumulation,row("fii",kind:.fiis,value:20000,income:200)])
        XCTAssertEqual(data.monthlyIncome,200);XCTAssertFalse(data.incomeIsPartial)
        XCTAssertNil(data.groups.first{$0.kind == .fixedIncome}?.monthlyIncome)
        XCTAssertEqual(data.incomeShare(data.groups.first{$0.kind == .fiis}!),100)
    }
    func testPerAssetPartialFlagFollowsCoverageAndKeepsGroupingPartial() {
        var p=Portfolio();p.positions=[.init(id:"fii",symbol:"DEMO11",name:"FII",institution:"Banco",assetClass:.realEstate,quantity:10,marketValue:100,asOf:now)]
        p.movements=[.init(id:"receipt",date:now.addingTimeInterval(-40*86400),symbol:"DEMO11",institution:"Banco",kind:.income,description:"Rendimento",quantity:10,amount:12)]
        let partial=PassiveIncomeEngine.overview(p,scope:.family,now:now)
        XCTAssertTrue(partial.assets[0].incomeIsPartial);XCTAssertTrue(IncomeAssetBreakdownEngine.build(partial.assets).incomeIsPartial)
        let from=JourneyEngine.calendar.date(byAdding:.month,value:-12,to:JourneyEngine.monthStart(now))!,through=JourneyEngine.monthStart(now).addingTimeInterval(-1)
        p.journeyState.coverage=[.init(ownerID:nil,from:from,through:through,digest:JourneyEngine.receiptDigest(p,from:from,through:through))]
        let complete=PassiveIncomeEngine.overview(p,scope:.family,now:now)
        XCTAssertFalse(complete.assets[0].incomeIsPartial)
    }
    func testFamilyAndJointSharesAreNotAppliedTwiceInBreakdown()throws {
        let a=FamilyPerson(id:"a",name:"Ana",cloudUserID:"a"),b=FamilyPerson(id:"b",name:"Bruno",cloudUserID:"b")
        var p=Portfolio();var house=PropertyAsset();house.value=100000;house.rentalAmount=1000;p.wealthState.properties=[house]
        p.family=FamilyMetadata(id:"family",name:"Casa",principal:a);p.family?.people.append(b);try FamilyLedger.assignUnowned(&p,to:"a")
        p.family?.assignments["property:"+house.id.uuidString]=[.init("a",60),.init("b",40)]
        let family=IncomeAssetBreakdownEngine.build(PassiveIncomeEngine.overview(p,scope:.family,now:now).assets)
        let first=IncomeAssetBreakdownEngine.build(PassiveIncomeEngine.overview(p,scope:.person("a"),now:now).assets)
        let second=IncomeAssetBreakdownEngine.build(PassiveIncomeEngine.overview(p,scope:.person("b"),now:now).assets)
        XCTAssertEqual(family.count,1);XCTAssertEqual(family.knownValue,100000);XCTAssertEqual(family.monthlyIncome,1000)
        XCTAssertEqual(first.knownValue,60000);XCTAssertEqual(first.monthlyIncome,600);XCTAssertEqual(second.knownValue,40000);XCTAssertEqual(second.monthlyIncome,400)
        XCTAssertEqual(first.knownValue+second.knownValue,family.knownValue)
    }
}
