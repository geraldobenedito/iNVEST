import XCTest
import CSQLite
@testable import InvestCore

final class FamilyTests:XCTestCase {
    let now=Date(timeIntervalSince1970:1_800_000_000)
    func family() throws -> Portfolio {
        var p=Portfolio()
        var a=FamilyPerson(id:"a",name:"Ana",cloudUserID:"icloud-a")
        a.birthDate=MarketClient.brazilCalendar.date(byAdding:.year,value:-40,to:now);a.targetAge=50;a.finalAge=90;a.monthlyContribution=1000
        var b=FamilyPerson(id:"b",name:"Bruno",cloudUserID:"icloud-b")
        b.birthDate=MarketClient.brazilCalendar.date(byAdding:.year,value:-35,to:now);b.targetAge=55;b.finalAge=95;b.monthlyContribution=2000
        p.family=FamilyMetadata(id:"f",name:"Família",principal:a);p.family?.people.append(b)
        p.positions=[Position(id:"asset-a",symbol:"TEST3",name:"Empresa",assetClass:.brazilStocks,quantity:100,marketValue:2000)]
        try FamilyLedger.assignUnowned(&p,to:"a")
        return p
    }
    func preview(_ id:String,ownerAmount:Decimal=100)->ImportPreview {
        let m=Movement(id:"purchase",date:now,symbol:"TEST3",institution:"Banco",kind:.buy,description:"Compra",quantity:10,amount:ownerAmount)
        return .init(fingerprint:id,filename:id+".csv",positions:[],movements:[m],warnings:[],sheets:[],asOf:now,isPosition:false)
    }
    func testLedgerRoundTripAndTwoPeopleNeverDoubleCount() throws {
        let p=try family(),rows=try FamilyLedger.entities(p),roundtrip=try FamilyLedger.portfolio(rows)
        XCTAssertEqual(try FamilyLedger.entities(roundtrip),rows)
        XCTAssertEqual(FamilyLedger.projection(p,personID:nil).total,2000)
        XCTAssertEqual(FamilyLedger.projection(p,personID:"a").total,2000)
        XCTAssertEqual(FamilyLedger.projection(p,personID:"b").total,0)
    }
    func testPropertyAndDebtUseIndependentExplicitShares() throws {
        var p=try family(),w=WealthState();var property=PropertyAsset();property.value=800000;property.ownership=50
        var debt=Liability();debt.balance=100000;debt.propertyID=property.id
        w.properties=[property];w.liabilities=[debt];p.wealthState=w
        p.family?.assignments["property:"+property.id.uuidString]=[.init("a",25),.init("b",75)]
        p.family?.assignments["liability:"+debt.id.uuidString]=[.init("a",80),.init("b",20)]
        XCTAssertEqual(FamilyLedger.projection(p,personID:"a").netWorth,22000)
        XCTAssertEqual(FamilyLedger.projection(p,personID:"b").netWorth,280000)
        XCTAssertEqual(FamilyLedger.projection(p,personID:nil).netWorth,302000)
    }
    func testRemovedPersonLeavesTotalsAndRecoversOnlyOwnAssets() throws {
        var p=try family();p.family?.people[1].inactive=true
        var w=WealthState(),entry=CashEntry();entry.amount=1200;entry.received=true;entry.recurring=true;entry.date=now
        w.entries=[entry];w.plan=LifePlan();p.wealthState=w;p.family?.assignments["entry:"+entry.id.uuidString]=[.init("b",100)]
        XCTAssertEqual(IncomeEngine.recurring(FamilyLedger.projection(p,personID:nil),at:now),0)
        let recovery=FamilyLedger.recovery(p,personID:"b")
        XCTAssertNil(recovery.family);XCTAssertNil(recovery.wealthState.plan)
        XCTAssertTrue(recovery.positions.isEmpty);XCTAssertEqual(recovery.wealthState.entries[0].amount,1200)
    }
    func testMemberLimitIdentityAndAllocationValidation() throws {
        var p=try family();p.family?.assignments["position:asset-a"]=[.init("a",40),.init("b",40)]
        XCTAssertThrowsError(try p.family!.validate())
        p=try family();for i in 0..<5 {p.family?.people.append(.init(name:"Pessoa",cloudUserID:"u-\(i)"))}
        XCTAssertThrowsError(try p.family!.validate())
        p=try family();p.family?.people[1].cloudUserID="icloud-a";XCTAssertThrowsError(try p.family!.validate())
    }
    func testConcurrentIndependentChangesMergeAndSameRecordConflicts() throws {
        let p=try family(),base=try FamilyLedger.entities(p)
        var first=p;first.positions[0].marketValue=3000
        let op=FamilyOperation(before:base,after:try FamilyLedger.entities(first),actorID:"a",label:"Avaliação")
        var second=p;second.family?.people[1].name="B"
        let merged=try op.applying(to:FamilyLedger.entities(second))
        XCTAssertEqual(try FamilyLedger.portfolio(merged).total,3000)
        second.positions[0].marketValue=4000
        XCTAssertThrowsError(try op.applying(to:FamilyLedger.entities(second)))
        let resolved=try op.rebased(on:FamilyLedger.entities(second)).applying(to:FamilyLedger.entities(second))
        XCTAssertEqual(try FamilyLedger.portfolio(resolved).total,3000)
        XCTAssertEqual(try op.applying(to:merged),merged)
    }
    func testTamperedRecordIdentityAndMissingOwnershipAreRejected() throws {
        let p=try family(),base=try FamilyLedger.entities(p)
        var next=p;next.positions[0].marketValue=9
        var op=FamilyOperation(before:base,after:try FamilyLedger.entities(next),actorID:"a",label:"Teste")
        op.changes[0].after?.id="position:wrong"
        XCTAssertThrowsError(try op.applying(to:base))
        next=p;next.family?.assignments.removeValue(forKey:"position:asset-a")
        XCTAssertThrowsError(try FamilyOperation(before:base,after:FamilyLedger.entities(next),actorID:"a",label:"Sem dono").applying(to:base))
    }
    func testImportIdenticalRowsAreDistinctPerOwnerAndCostIsSeparate() throws {
        var p=try family()
        p=try FamilyImport.apply(preview("file",ownerAmount:100),to:p,personID:"a")
        p=try FamilyImport.apply(preview("file",ownerAmount:200),to:p,personID:"b")
        XCTAssertEqual(p.movements.count,2);XCTAssertEqual(p.imports.count,2)
        XCTAssertEqual(CostBasisEngine.calculate(symbol:"TEST3",movements:FamilyLedger.projection(p,personID:"a").movements).average,10)
        XCTAssertEqual(CostBasisEngine.calculate(symbol:"TEST3",movements:FamilyLedger.projection(p,personID:"b").movements).average,20)
        let again=try FamilyImport.apply(preview("file",ownerAmount:100),to:p,personID:"a")
        XCTAssertEqual(again.movements.count,2)
    }
    func testUndoRetainsOtherOwnerAndIndependentChanges() throws {
        var p=try FamilyImport.apply(preview("one"),to:family(),personID:"a")
        p=try FamilyImport.apply(preview("two"),to:p,personID:"b")
        p.positions[0].marketValue=5555
        let undone=try FamilyUndo.preview("owner-a-one",in:p)
        XCTAssertEqual(undone.total,5555);XCTAssertEqual(undone.movements.count,1)
        XCTAssertEqual(undone.imports[0].id,"owner-b-two")
    }
    func testOverlappingImportsCanBothBeUndoneWithoutOrphans() throws {
        var p=try FamilyImport.apply(preview("one"),to:family(),personID:"a")
        p=try FamilyImport.apply(preview("two"),to:p,personID:"a")
        XCTAssertEqual(p.movements.count,1)
        p=try FamilyUndo.preview("owner-a-one",in:p);XCTAssertEqual(p.movements.count,1)
        p=try FamilyUndo.preview("owner-a-two",in:p);XCTAssertTrue(p.movements.isEmpty);XCTAssertTrue(p.imports.isEmpty)
    }
    func testUndoRejectsChangedImportedRowAndCostDependency() throws {
        var p=try FamilyImport.apply(preview("one"),to:family(),personID:"a")
        p.movements[0].amount=999
        XCTAssertThrowsError(try FamilyUndo.preview("owner-a-one",in:p))
        p=try FamilyImport.apply(preview("one"),to:family(),personID:"a")
        var event=CostEvent();event.sourceID=p.movements[0].id;var w=p.wealthState;w.costEvents=[event];p.wealthState=w
        XCTAssertThrowsError(try FamilyUndo.preview("owner-a-one",in:p))
    }
    func testIndividualEditKeepsOtherPersonsPropertyShare() throws {
        var p=try family(),w=WealthState();var property=PropertyAsset();property.value=1000;w.properties=[property];p.wealthState=w
        p.family?.assignments["property:"+property.id.uuidString]=[.init("a",25),.init("b",75)]
        let visible=FamilyLedger.projection(p,personID:"a");var modified=visible;w=modified.wealthState;w.properties[0].value=2000;modified.wealthState=w
        let next=try FamilyImport.merging(before:visible,after:modified,canonical:p,personID:"a",scope:.person("a"))
        XCTAssertEqual(next.wealthState.properties[0].ownership,100)
        XCTAssertEqual(FamilyLedger.projection(next,personID:"b").wealthState.properties[0].ownedValue,1500)
        modified.wealthState.properties=[]
        XCTAssertThrowsError(try FamilyImport.merging(before:visible,after:modified,canonical:p,personID:"a",scope:.person("a")))
    }
    func testHistoryRequiresSameDayCompleteOwnerCoverage() throws {
        var p=try family();var other=p.positions[0];other.id="asset-b";p.positions.append(other);p.family?.assignments["position:asset-b"]=[.init("b",100)]
        let one=ValuationSnapshot(date:now,total:1000,source:"A"),two=ValuationSnapshot(date:now,total:2000,source:"B")
        p.history=[one];p.family?.assignments["history:"+one.id.uuidString]=[.init("a",100)]
        XCTAssertTrue(FamilyLedger.projection(p,personID:nil).history.isEmpty)
        p.history.append(two);p.family?.assignments["history:"+two.id.uuidString]=[.init("b",100)]
        XCTAssertEqual(FamilyLedger.projection(p,personID:nil).history.first?.total,3000)
        p.history[1].date=now.addingTimeInterval(86400)
        XCTAssertTrue(FamilyLedger.projection(p,personID:nil).history.isEmpty)
    }
    func testFamilyPlanRequiresBothDatesAndHonorsSeparateContributionPhases() throws {
        var p=try family(),w=WealthState(),plan=LifePlan();plan.confirmed=true;plan.monthlyGoal=5000;w.plan=plan;p.wealthState=w
        let base=try XCTUnwrap(FamilyGoalEngine.project(p,now:now))
        p.family?.people[1].monthlyContribution=0
        let less=try XCTUnwrap(FamilyGoalEngine.project(p,now:now))
        XCTAssertGreaterThan(base.projected,less.projected);XCTAssertLessThan(base.required,less.required)
        p.family?.people[1].birthDate=nil;XCTAssertNil(FamilyGoalEngine.project(p,now:now))
    }
    func testMergingSameLocalUUIDCannotReassignAnotherPersonsAsset() throws {
        var p=try family(),solo=Portfolio(),w=WealthState();var property=PropertyAsset();property.value=100000
        w.properties=[property];solo.wealthState=w;p.wealthState=w
        p.family?.assignments["property:"+property.id.uuidString]=[.init("a",100)]
        XCTAssertThrowsError(try FamilyImport.mergeIndividual(solo,into:p,personID:"b"))
        XCTAssertEqual(p.family?.assignments["property:"+property.id.uuidString]?.first?.personID,"a")
    }
    func testJointInvestmentsHaveExplicitSharesAndEmptyNamesAreRejected() throws {
        var p=try family();p.family?.assignments["position:asset-a"]=[.init("a",50),.init("b",50)]
        XCTAssertNoThrow(try p.family!.validate())
        XCTAssertEqual(FamilyLedger.projection(p,personID:"a").total,1000)
        XCTAssertEqual(FamilyLedger.projection(p,personID:"b").total,1000)
        p=try family();p.family?.people[1].name="  ";XCTAssertThrowsError(try p.family!.validate())
    }
    func testExcludingAnAdultFromPlanExcludesTheirCapitalWithoutChangingFamilyTotals() throws {
        var p=try family();p.family?.people[0].participatesInPlan=false
        XCTAssertEqual(FamilyGoalEngine.planningPortfolio(p).investableCapital,0)
        XCTAssertEqual(FamilyLedger.projection(p,personID:nil).investableCapital,2000)
    }
    func testActivatingExistingPortfolioNamespacesImportsWithoutDuplicatingOnReimport() throws {
        var solo=try ImportJournal.apply(preview("existing"),to:Portfolio())
        var event=CostEvent();event.sourceID="purchase";event.symbol="TEST3";event.kind = .buy;event.amount=100;event.quantity=10
        var w=solo.wealthState;w.costEvents=[event];w.plan=LifePlan();solo.wealthState=w
        solo.availableCash=750;solo.cashConfirmedAt=now
        let metadata=try family().family!
        let activated=try FamilyImport.activate(solo,metadata:metadata,personID:"a")
        XCTAssertEqual(activated.movements[0].id,"owner-a-purchase")
        XCTAssertEqual(activated.wealthState.costEvents[0].sourceID,"owner-a-purchase")
        XCTAssertNotNil(activated.wealthState.plan)
        XCTAssertEqual(FamilyLedger.projection(activated,personID:"a").availableCash,750)
        let again=try FamilyImport.apply(preview("existing"),to:activated,personID:"a")
        XCTAssertEqual(again.movements.count,1);XCTAssertEqual(again.imports.count,1)
        XCTAssertTrue((again.familyBatches ?? []).isEmpty)
        XCTAssertNoThrow(try FamilyOperation(before:[:],after:FamilyLedger.entities(activated),actorID:"a",label:"Ativar").applying(to:[:]))
    }
    func testCashIsSeparatePerPersonAndFamilyRequiresEveryBalance() throws {
        var p=try family();p.familyCash=[.init(personID:"a",amount:750,confirmedAt:now)]
        XCTAssertNil(FamilyLedger.projection(p,personID:nil).availableCash)
        XCTAssertEqual(FamilyLedger.projection(p,personID:"a").availableCash,750)
        p.familyCash?.append(.init(personID:"b",amount:250,confirmedAt:now.addingTimeInterval(-100)))
        XCTAssertEqual(FamilyLedger.projection(p,personID:nil).availableCash,1000)
        XCTAssertEqual(FamilyLedger.projection(p,personID:nil).cashConfirmedAt,now.addingTimeInterval(-100))
        let recovered=FamilyLedger.recovery(p,personID:"b")
        XCTAssertEqual(recovered.availableCash,250);XCTAssertNil(recovered.familyCash)
    }
    func testChangingOnePersonsCashPreservesOtherBalancesAndRoundTrips() throws {
        var p=try family();p.familyCash=[.init(personID:"a",amount:100,confirmedAt:now),.init(personID:"b",amount:200,confirmedAt:now)]
        let visible=FamilyLedger.projection(p,personID:"a");var next=visible
        next.familyCash=[.init(personID:"a",amount:300,confirmedAt:now)]
        let merged=try FamilyImport.merging(before:visible,after:next,canonical:p,personID:"a",scope:.person("a"))
        XCTAssertEqual(FamilyLedger.projection(merged,personID:nil).availableCash,500)
        let rows=try FamilyLedger.entities(merged)
        XCTAssertEqual(try FamilyLedger.entities(FamilyLedger.portfolio(rows)),rows)
    }
    func testGuestBringsOnlyOwnCashIntoFamily() throws {
        var p=try family();p.familyCash=[.init(personID:"a",amount:700,confirmedAt:now)]
        var guest=Portfolio();guest.availableCash=300;guest.cashConfirmedAt=now
        p=try FamilyImport.mergeIndividual(guest,into:p,personID:"b")
        XCTAssertEqual(FamilyLedger.projection(p,personID:nil).availableCash,1000)
    }
    func testConcurrentInvitationsAndDifferentProfilesMergeWithoutLosingPeople() throws {
        let p=try family(),base=try FamilyLedger.entities(p)
        var one=p;one.family?.people.append(.init(id:"c",name:"Clara",cloudUserID:"icloud-c"))
        var two=p;two.family?.people.append(.init(id:"d",name:"Davi",cloudUserID:"icloud-d"))
        let first=FamilyOperation(before:base,after:try FamilyLedger.entities(one),actorID:"c",label:"Entrar")
        let second=FamilyOperation(before:base,after:try FamilyLedger.entities(two),actorID:"d",label:"Entrar")
        let merged=try FamilyLedger.portfolio(second.applying(to:first.applying(to:base)))
        XCTAssertEqual(Set(merged.family!.people.map(\.id)),Set(["a","b","c","d"]))
        var editA=p;editA.family?.people[0].monthlyContribution=111
        var editB=p;editB.family?.people[1].monthlyContribution=222
        let opA=FamilyOperation(before:base,after:try FamilyLedger.entities(editA),actorID:"a",label:"Aporte")
        let opB=FamilyOperation(before:base,after:try FamilyLedger.entities(editB),actorID:"b",label:"Aporte")
        let edited=try FamilyLedger.portfolio(opB.applying(to:opA.applying(to:base)))
        XCTAssertEqual(edited.family?.people.first{$0.id=="a"}?.monthlyContribution,111)
        XCTAssertEqual(edited.family?.people.first{$0.id=="b"}?.monthlyContribution,222)
    }
    func testActivationPreservesPersonalDatesAndContributionFromExistingPlan() throws {
        var source=Portfolio(),w=WealthState(),plan=LifePlan();plan.monthlyContribution=321;plan.targetAge=58;w.plan=plan;source.wealthState=w
        let person=FamilyPerson(id:"a",name:"Ana",cloudUserID:"icloud-a")
        let activated=try FamilyImport.activate(source,metadata:FamilyMetadata(name:"Família",principal:person),personID:"a")
        XCTAssertEqual(activated.family?.people.first?.birthDate,plan.birthDate)
        XCTAssertEqual(activated.family?.people.first?.targetAge,58)
        XCTAssertEqual(activated.family?.people.first?.monthlyContribution,321)
    }
    func testSQLitePersistsOutboxAtomicallyAndSeparatesAccounts() throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
        defer{try? FileManager.default.removeItem(at:url)}
        let p=try family(),op=FamilyOperation(before:[:],after:try FamilyLedger.entities(p),actorID:"a",label:"Inicial")
        do {
            let db=try FamilyDatabase(url:url)
            try db.enqueue(op,portfolio:p,workspace:"account-a:family")
            try db.enqueue(op,portfolio:p,workspace:"account-a:family")
            XCTAssertEqual(try db.value([FamilyOperation].self,"outbox",in:"account-a:family")?.count,1)
            XCTAssertNil(try db.value(Portfolio.self,"portfolio",in:"account-b:family"))
            XCTAssertThrowsError(try db.transactionThrowing {try db.set("bad","portfolio",in:"account-a:family");throw FamilyError.corruptOperation})
        }
        let reopened=try FamilyDatabase(url:url)
        XCTAssertEqual(try reopened.value(Portfolio.self,"portfolio",in:"account-a:family")?.total,2000)
        XCTAssertEqual(try reopened.value([FamilyOperation].self,"outbox",in:"account-a:family")?.first?.id,op.id)
        XCTAssertEqual(try reopened.outboxCount(in: "account-a:family"), 1)
        XCTAssertEqual(try reopened.outboxCount(in: "account-b:family"), 0)
    }

    func testSQLiteMigratesExistingOutboxAndAnOlderWriterInvalidatesTheCount() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("family.sqlite")
        let portfolio = try family()
        let first = FamilyOperation(before: [:], after: try FamilyLedger.entities(portfolio), actorID: "a", label: "Criar")
        let second = FamilyOperation(before: [:], after: [:], actorID: "a", label: "Outra alteração")
        let legacyBytes = try FamilyCodec.encode([first])
        let legacyPayload = legacyBytes.map { String(format: "%02x", $0) }.joined()
        var oldConnection: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &oldConnection), SQLITE_OK)
        defer { sqlite3_close(oldConnection) }
        XCTAssertEqual(sqlite3_exec(oldConnection, """
            CREATE TABLE cache(workspace TEXT NOT NULL,key TEXT NOT NULL,payload BLOB NOT NULL,PRIMARY KEY(workspace,key));
            INSERT INTO cache(workspace,key,payload) VALUES('home','outbox',X'\(legacyPayload)');
            """, nil, nil, nil), SQLITE_OK)

        let db = try FamilyDatabase(url: url)
        XCTAssertEqual(try db.data("outbox", in: "home"), legacyBytes)
        XCTAssertEqual(try db.outboxCount(in: "home"), 1)
        try db.enqueue(contentsOf: [first, second, second], portfolio: portfolio, workspace: "home")
        XCTAssertEqual(try db.outboxCount(in: "home"), 2)
        XCTAssertEqual(try db.value([FamilyOperation].self, "outbox", in: "home")?.map(\.id), [first.id, second.id])

        XCTAssertEqual(sqlite3_exec(oldConnection, """
            INSERT OR REPLACE INTO cache(workspace,key,payload) VALUES('home','outbox',X'\(legacyPayload)')
            """, nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(try db.outboxCount(in: "home"), 1)
        try db.setData(Data(), "test-empty", in: "other")
        XCTAssertEqual(try db.data("test-empty", in: "other"), Data())
        try db.clearWorkspace("home")
        XCTAssertEqual(try db.outboxCount(in: "home"), 0)
        XCTAssertEqual(try db.data("test-empty", in: "other"), Data())
    }
    func testInitialCommitWithFractionalMoneyAndDates() throws {
        for index in 0..<100 {
            var p=Portfolio()
            p.positions=[.init(id:"p",symbol:"TEST3",name:"Teste",assetClass:.brazilStocks,quantity:Decimal(string:"1.2345678901234567")!,marketValue:Decimal(string:"12345.678901234567")!,asOf:Date(timeIntervalSince1970:1795600000.123456+Double(index)/123))]
            var plan=LifePlan();plan.confirmed=true;p.wealthState.plan=plan
            let person=FamilyPerson(id:"a",name:"Ana",cloudUserID:"cloud-a")
            let family=try FamilyImport.activate(p,metadata:.init(name:"Casa",principal:person),personID:"a")
            let rows=try FamilyLedger.entities(family)
            let decoded=try FamilyLedger.entities(FamilyLedger.portfolio(rows))
            XCTAssertEqual(rows,decoded)
            _ = try FamilyOperation(before:[:],after:rows,actorID:"a",label:"Criar").applying(to:[:])
        }
    }

    func testActivationPersistsQueueAndSessionInOneTransaction() throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
        defer{try? FileManager.default.removeItem(at:url)}
        let db=try FamilyDatabase(url:url),p=try family()
        let op=FamilyOperation(before:[:],after:try FamilyLedger.entities(p),actorID:"a",label:"Criar")
        try db.transactionThrowing {
            try db.enqueue(op,portfolio:p,workspace:"family")
            try db.set("family","session",in:"installation")
        }
        XCTAssertEqual(try db.value(String.self,"session",in:"installation"),"family")
        XCTAssertEqual(try db.value([FamilyOperation].self,"outbox",in:"family")?.count,1)
    }

    func testOuterRollbackAlsoRollsBackNestedEnqueueAndSession() throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
        defer{try? FileManager.default.removeItem(at:url)}
        let db=try FamilyDatabase(url:url),p=try family()
        let op=FamilyOperation(before:[:],after:try FamilyLedger.entities(p),actorID:"a",label:"Criar")
        XCTAssertThrowsError(try db.transactionThrowing {
            try db.enqueue(op,portfolio:p,workspace:"family")
            try db.set("family","session",in:"installation")
            throw FamilyError.invalidIdentity
        })
        XCTAssertNil(try db.data("session",in:"installation"))
        XCTAssertNil(try db.data("outbox",in:"family"))
        XCTAssertNil(try db.data("portfolio",in:"family"))
        XCTAssertEqual(try db.outboxCount(in: "family"), 0)
        try db.enqueue(op,portfolio:p,workspace:"family")
        XCTAssertEqual(try db.value([FamilyOperation].self,"outbox",in:"family")?.count,1)
        XCTAssertEqual(try db.outboxCount(in: "family"), 1)
    }
    func testCaughtNestedFailureDoesNotRollbackOuterWrites() throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
        defer{try? FileManager.default.removeItem(at:url)}
        let db=try FamilyDatabase(url:url)
        try db.transactionThrowing {
            try db.set("before","kept",in:"family")
            XCTAssertThrowsError(try db.transactionThrowing {
                try db.set("inner","discarded",in:"family")
                throw FamilyError.invalidIdentity
            })
            try db.set("after","alsoKept",in:"family")
        }
        XCTAssertEqual(try db.value(String.self,"kept",in:"family"),"before")
        XCTAssertEqual(try db.value(String.self,"alsoKept",in:"family"),"after")
        XCTAssertNil(try db.data("discarded",in:"family"))
    }

}
