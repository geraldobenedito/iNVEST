import Foundation

public enum FamilyImport {
    public static func activate(_ source:Portfolio,metadata:FamilyMetadata,personID:String) throws -> Portfolio {
        guard source.family==nil else{throw FamilyError.invalidMembership}
        var metadata=metadata
        if let plan=source.wealthState.plan,let index=metadata.people.firstIndex(where:{$0.id==personID}),metadata.people[index].birthDate==nil {
            metadata.people[index].birthDate=plan.birthDate;metadata.people[index].targetAge=plan.targetAge
            metadata.people[index].finalAge=plan.finalAge;metadata.people[index].monthlyContribution=plan.monthlyContribution
        }
        var base=Portfolio();base.family=metadata;base.targets=source.targets;base.watchlist=source.watchlist
        var wealth=WealthState();wealth.plan=source.wealthState.plan;base.wealthState=wealth
        return try mergeIndividual(source,into:base,personID:personID)
    }
    public static func scoped(_ preview:ImportPreview,to personID:String)->ImportPreview {
        if preview.scopeOwnerID==personID {return preview}
        var copy=preview;copy.scopeOwnerID=personID
        let prefix="owner-"+personID+"-"
        func name(_ value:String)->String {value.hasPrefix(prefix) ? value:prefix+value}
        copy.fingerprint=name(preview.fingerprint)
        copy.removedPositionIDs=preview.removedPositionIDs.map(name)
        copy.positions=preview.positions.map { value in var p=value;p.id=name(p.id);p.importIdentity=p.importIdentity.map(name);return p }
        copy.movements=preview.movements.map { value in var m=value;m.id=name(m.id);m.legacyImportID=m.legacyImportID.map(name);return m }
        return copy
    }
    public static func apply(_ preview:ImportPreview,to canonical:Portfolio,personID:String) throws -> Portfolio {
        guard preview.scopeOwnerID==nil || preview.scopeOwnerID==personID else{throw FamilyError.missingOwner}
        guard canonical.family?.people.contains(where:{$0.id==personID && !$0.inactive}) == true else{throw FamilyError.missingOwner}
        var individual=FamilyLedger.projection(canonical,personID:personID)
        individual.family=nil
        var selection=scoped(preview,to:personID)
        if individual.imports.contains(where:{$0.id==selection.fingerprint && ($0.parserVersion ?? 1)>=selection.parserVersion}) {return canonical}
        var wholeJoint:[Position]=[]
        for i in selection.positions.indices {
            guard let existing=canonical.positions.first(where:{$0.id==selection.positions[i].id}) else{continue}
            let shares=canonical.family?.assignments["position:"+existing.id] ?? []
            if shares.count>1 {
                guard selection.confirmedJointPositions.contains(existing.id),let fraction=shares.first(where:{$0.personID==personID}).map({$0.percent/100}),fraction>0 else{throw BrokerImportError.jointHolding}
                if selection.positions[i].costBasis==nil,selection.positions[i].quantity==existing.quantity {selection.positions[i].costBasis=existing.costBasis}
                wholeJoint.append(selection.positions[i])
                selection.positions[i].quantity *= fraction
                selection.positions[i].marketValue=selection.positions[i].marketValue.map{$0*fraction}
                selection.positions[i].costBasis=selection.positions[i].costBasis.map{$0*fraction}
                selection.positions[i].loanedQuantity=selection.positions[i].loanedQuantity.map{$0*fraction}
            } else {guard shares.count==1,shares[0].personID==personID else{throw FamilyError.missingOwner}}
        }
        let after=try B3Importer.applying(selection,to:individual)
        var next=try merging(before:individual,after:after,canonical:canonical,personID:personID,scope:.person(personID))
        for joint in wholeJoint {if let i=next.positions.firstIndex(where:{$0.id==joint.id}) {next.positions[i]=joint}}
        PortfolioTimeline.captureImport(selection, before: canonical, after: &next, ownerID: personID)
        let originalID = selection.fingerprint
        let batchID = (canonical.familyBatches ?? []).contains(where: { $0.id == originalID && !$0.undone })
            ? FamilyBatch.reprocessedID(originalID, version: selection.parserVersion) : originalID
        if next.imports.contains(where: { $0.id == originalID }),
           !(canonical.familyBatches ?? []).contains(where: { $0.id == batchID && !$0.undone }) {
            let operation=FamilyOperation(before:try FamilyLedger.entities(canonical),after:try FamilyLedger.entities(next),actorID:personID,label:preview.filename)
            guard !operation.changes.isEmpty else{return next}
            let observed=selection.movements.map{"movement:"+$0.id}
            let batch=FamilyBatch(id:batchID,name:preview.filename,ownerID:personID,changes:operation.changes,observed:observed)
            next.familyBatches=(next.familyBatches ?? []).filter{$0.id != batch.id}+[batch]
        }
        return next
    }
    public static func mergeIndividual(_ source:Portfolio,into family:Portfolio,personID:String) throws -> Portfolio {
        guard source.family==nil else{throw FamilyError.invalidMembership}
        var incoming=source;incoming.familyCash=nil;incoming.schemaVersion=5
        var p=family
        // Local financial identities are namespaced by person, never by filename alone.
        let prefix="owner-"+personID+"-"
        func name(_ value:String)->String {value.hasPrefix(prefix) ? value:prefix+value}
        incoming.positions=incoming.positions.map {v in var x=v;x.id=name(x.id);x.importIdentity=x.importIdentity.map(name);return x}
        incoming.movements=incoming.movements.map {v in var x=v;x.id=name(x.id);x.legacyImportID=x.legacyImportID.map(name);return x}
        incoming.imports=incoming.imports.map { record in
            var record = record
            record.id = name(record.id)
            if var mark = record.wealthMilestone, let balance = mark.individual {
                mark.individual = nil
                mark.family = nil
                mark.members = [personID: balance]
                record.wealthMilestone = mark
            } else { record.wealthMilestone = nil }
            return record
        }
        var w=incoming.wealthState;w.journal=[];w.plan=nil;w.costEvents=w.costEvents.map{v in var x=v;x.sourceID=x.sourceID.map(name);return x};incoming.wealthState=w
        func sourceKey(_ key:String)->String {
            if key=="cash:solo" {return "cash:"+personID}
            for kind in ["position:","movement:"] where key.hasPrefix(kind) {return kind+name(String(key.dropFirst(kind.count)))}
            return key
        }
        incoming.journeyState.assets=incoming.journeyState.assets.map{var v=$0;v.id=sourceKey(v.id);return v}
        incoming.journeyState.receipts=incoming.journeyState.receipts.map{var v=$0;v.id=sourceKey(v.id);v.assetID=v.assetID.map(sourceKey);return v}
        incoming.journeyState.contributions=incoming.journeyState.contributions.map{var v=$0;v.id=name(v.id);v.ownerID=personID;v.sourceMovementID=v.sourceMovementID.map(name);return v}
        incoming.journeyState.coverage=[];incoming.journeyState.baselines=[]
        var rows=try FamilyLedger.entities(p)
        let input=try FamilyLedger.entities(incoming)
        for (key,row) in input where FamilyLedger.ownedKinds.contains(row.kind) || [.assetPolicy,.receiptPolicy,.capitalFlow].contains(row.kind) {
            if let existing=rows[key] {
                let shares=family.family?.assignments[key] ?? []
                guard existing==row,(!FamilyLedger.ownedKinds.contains(row.kind) || (shares.count==1 && shares[0].personID==personID)) else{throw FamilyError.conflict([key])}
            }
            rows[key]=row
        }
        p=try FamilyLedger.portfolio(rows)
        guard var metadata=p.family else{throw FamilyError.invalidMembership}
        for (key,row) in input where FamilyLedger.ownedKinds.contains(row.kind) {metadata.assignments[key]=[.init(personID,100)]}
        p.family=metadata
        if let amount=source.availableCash,let date=source.cashConfirmedAt {
            var balances=p.familyCash ?? [];balances.removeAll{$0.personID==personID};balances.append(.init(personID:personID,amount:amount,confirmedAt:date));p.familyCash=balances
        }
        try metadata.validate();return p
    }
    public static func merging(before:Portfolio,after:Portfolio,canonical:Portfolio,personID:String,scope:FamilyScope) throws -> Portfolio {
        let old=try FamilyLedger.entities(before),next=try FamilyLedger.entities(after)
        var rows=try FamilyLedger.entities(canonical)
        for key in Set(old.keys).union(next.keys) where old[key] != next[key] {
            if var row=next[key] {
                if FamilyLedger.ownedKinds.contains(row.kind),case .person(let id)=scope,
                   let shares=canonical.family?.assignments[key],old[key] != nil {
                    let f=shares.filter{$0.personID==id}.map(\.percent).reduce(0,+)/100
                    guard f>0 else{throw FamilyError.missingOwner}
                    row=try scaled(row,by:1/f)
                }
                rows[key]=row
            } else {
                if case .person=scope,(canonical.family?.assignments[key]?.count ?? 0)>1 {throw FamilyError.conflict(["Exclua o registro conjunto na visão Família após conferir o impacto."])}
                rows.removeValue(forKey:key)
                rows.removeValue(forKey:"ownership:"+key)
            }
        }
        var p=try FamilyLedger.portfolio(rows)
        try FamilyLedger.assignUnowned(&p,to:personID)
        return p
    }
    private static func scaled(_ row:FamilyEntity,by factor:Decimal) throws -> FamilyEntity {
        var result=row;let d=JSONDecoder()
        switch row.kind {
        case .position:var p=try d.decode(Position.self,from:row.payload);p.quantity *= factor;p.marketValue=p.marketValue.map{$0*factor};p.costBasis=p.costBasis.map{$0*factor};p.loanedQuantity=p.loanedQuantity.map{$0*factor};result.payload=try FamilyCodec.encode(p)
        case .movement:var p=try d.decode(Movement.self,from:row.payload);p.quantity *= factor;p.amount=p.amount.map{$0*factor};result.payload=try FamilyCodec.encode(p)
        case .property:var p=try d.decode(PropertyAsset.self,from:row.payload);p.ownership *= factor;result.payload=try FamilyCodec.encode(p)
        case .liability:var p=try d.decode(Liability.self,from:row.payload);p.balance *= factor;result.payload=try FamilyCodec.encode(p)
        case .entry:var p=try d.decode(CashEntry.self,from:row.payload);p.amount *= factor;result.payload=try FamilyCodec.encode(p)
        case .costEvent:var p=try d.decode(CostEvent.self,from:row.payload);p.quantity *= factor;p.amount *= factor;p.fees *= factor;result.payload=try FamilyCodec.encode(p)
        case .order:var p=try d.decode(PlannedOrder.self,from:row.payload);p.quantity *= factor;result.payload=try FamilyCodec.encode(p)
        case .history:var p=try d.decode(ValuationSnapshot.self,from:row.payload);p.total *= factor;result.payload=try FamilyCodec.encode(p)
        default:break
        }
        return result
    }
}
public enum FamilyGoalEngine {
    public static func planningPortfolio(_ original:Portfolio)->Portfolio {
        var selection=original
        if var family=selection.family {
            for index in family.people.indices where !family.people[index].participatesInPlan {family.people[index].inactive=true}
            selection.family=family
        }
        return FamilyLedger.projection(selection,personID:nil)
    }
    public static func project(_ original:Portfolio,now:Date=Date())->ProjectionResult? {
        let p=planningPortfolio(original)
        guard let family=p.family,let plan=p.wealthState.plan,plan.confirmed,p.unpricedCount==0 else{return nil}
        let people=family.people.filter{!$0.inactive && $0.participatesInPlan}
        guard !people.isEmpty,people.allSatisfy({$0.birthDate != nil && $0.birthDate!<=now && $0.targetAge>=18 && $0.targetAge<=100 && $0.finalAge<=120 && $0.targetAge<$0.finalAge && $0.monthlyContribution>=0 && $0.householdSupport>=0}) else{return nil}
        guard plan.inflation > -100,plan.inflation<=100 else{return nil}
        let calendar=MarketClient.brazilCalendar
        let targets=people.map{calendar.date(byAdding:.year,value:$0.targetAge,to:$0.birthDate!)!}
        let first=max(now,targets.min()!),last=max(now,targets.max()!)
        let final=people.map{calendar.date(byAdding:.year,value:$0.finalAge,to:$0.birthDate!)!}.max()!
        let months=max(1,calendar.dateComponents([.month],from:now,to:final).month ?? 0)
        let r=pow(1+plan.realReturn/100,1/12.0)-1,y=pow(1+plan.realIncomeRate/100,1/12.0)-1
        guard months<=1440,r.isFinite,y>0,plan.monthlyGoal>=0,plan.realReturn > -100,plan.realReturn<=30,plan.realIncomeRate<=30,(plan.withdrawals || plan.realIncomeRate<=plan.realReturn) else{return nil}
        let start=FinancialFormat.double(p.investableCapital)
        func flows(_ offset:Int)->(Double,Double) {
            let date=calendar.date(byAdding:.month,value:offset,to:now)!
            var contribution=0.0,support=0.0
            for person in people {
                let target=calendar.date(byAdding:.year,value:person.targetAge,to:person.birthDate!)!
                if date<target {contribution += FinancialFormat.double(person.monthlyContribution);support += FinancialFormat.double(person.householdSupport)}
            }
            let recurring=PassiveIncomeEngine.externalMonthly(p,at:date)
            let need=date<first ? 0:max(0,FinancialFormat.double(plan.monthlyGoal-recurring)-support)
            return (contribution,need)
        }
        let monthlyFlows=(1...months).map(flows)
        func simulate(_ initial:Double,extra:Double=0)->(Double,Double,[Double]) {
            var value=initial,low=initial,points=[initial],atTarget=initial
            let lastOffset=max(0,calendar.dateComponents([.month],from:now,to:last).month ?? 0)
            for m in 1...months {
                let (contribution,need)=monthlyFlows[m-1]
                if plan.withdrawals {value=value*(1+r)+contribution+(m<=lastOffset ? extra:0)-need;low=min(low,value)}
                else {value=value*(1+r)+contribution+(m<=lastOffset ? extra:0)-need;low=min(low,value-need/y)}
                if m==lastOffset {atTarget=value}
                if m%12==0 {points.append(value)}
            }
            return (atTarget,low,points)
        }
        // `required` is initial capital needed TODAY, including the registered future contributions.
        // Bisection evaluates each adult's contribution and retirement phase, not an averaged birthday.
        func required(_ contribution:Bool)->Double {
            var lo=0.0,hi=1.0
            while hi<1e25 && simulate(contribution ? start:hi,extra:contribution ? hi:0).1<0 {hi *= 2}
            for _ in 0..<100 {let mid=(lo+hi)/2;if simulate(contribution ? start:mid,extra:contribution ? mid:0).1>=0 {hi=mid}else{lo=mid}}
            return hi
        }
        let actual=simulate(start),needed=required(false)
        let additional=last<=now ? 0:required(true)
        guard actual.0.isFinite,needed<1e25,additional<1e25 else{return nil}
        return .init(projected:actual.0,required:needed,requiredContribution:additional,years:Double(calendar.dateComponents([.month],from:now,to:last).month ?? 0)/12,annualPoints:actual.2)
    }
}
