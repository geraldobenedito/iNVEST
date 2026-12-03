import Foundation

public struct RecurringIncomeStream:Sendable {
    public var assetID:String?
    public var ownershipKey:String
    public var amount:Decimal
    public var isExpense:Bool
    public var isFinancial:Bool
    public var isRental:Bool
}
public struct PassiveAsset:Identifiable,Sendable {
    public var asset:JourneyAsset
    public var id:String {asset.id}
    public var monthlyIncome:Decimal?
    public var method:String
    public var isJoint:Bool
    public var ownership:String
    public var kind:IncomeAssetKind = .other
    public var incomeIsPartial:Bool = false
    public var monthlyRate:Decimal? {guard let income=monthlyIncome,let value=asset.value,value>0 else{return nil};return income/value*100}
}
public struct PassiveIncomeOverview:Sendable {
    public var assets:[PassiveAsset]
    public var paperMonthly:Decimal
    public var rentMonthly:Decimal
    public var otherMonthly:Decimal
    public var monthlyCosts:Decimal
    public var productiveValue:Decimal
    public var productiveMonthlyIncome:Decimal
    public var isPartial:Bool
    public var hasKnownIncome:Bool
    public var annualStart:Date
    public var annualEnd:Date
    public var monthlyGross:Decimal {paperMonthly+rentMonthly+otherMonthly}
    public var monthlyNet:Decimal {monthlyGross-monthlyCosts}
    public var annualGross:Decimal {monthlyGross*12}
    public var monthlyRate:Decimal? {productiveValue>0 && hasKnownIncome && !assets.contains{$0.asset.purpose == .distributes && $0.asset.value==nil} ? productiveMonthlyIncome/productiveValue*100:nil}
    public var annualRate:Decimal? {monthlyRate.map{$0*12}}
    public var jointValue:Decimal {assets.filter(\.isJoint).compactMap(\.asset.value).reduce(0,+)}
    public var individualValue:Decimal {assets.filter{!$0.isJoint}.compactMap(\.asset.value).reduce(0,+)}
}
public enum PassiveIncomeEngine {
    public static func suggestedPurpose(_ position:Position,hasIncome:Bool,hasRecurringIncome:Bool=false)->AssetPurpose {
        if hasRecurringIncome {return .distributes}
        if position.brokerage?.isPrivatePension == true {return .accumulates}
        let payment = PaymentPattern.detect(position)
        if payment.installments != nil || payment == .accumulation { return .accumulates }
        let text=B3Importer.normalize(position.symbol+" "+position.name)
        if position.assetClass == .fixedIncome {
            if text.contains("principal") {return .accumulates}
            if text.contains("juros semestrais") || text.contains("ntn-f") || text.contains("ntn-c") || text.range(of:#"\bntn-b\b"#,options:.regularExpression) != nil {return .distributes}
            // Interest realized on a redemption does not establish a recurring distribution stream.
            if text.range(of:#"\b(cdb|lci|lca|lft|ltn)\b"#,options:.regularExpression) != nil || text.contains("tesouro") && ["selic","ipca","prefixado"].contains(where:text.contains) {return .accumulates}
            return hasIncome ? .distributes:.unknown
        }
        if hasIncome || position.assetClass == .realEstate && position.isListed {return .distributes}
        return .unknown
    }
    public static func weight(_ p:Portfolio,key:String,scope:FamilyScope)->Decimal {
        guard let f=p.family else{return 1}
        let active=Set(f.people.filter{!$0.inactive}.map(\.id))
        let selected:Set<String>;switch scope {case .family:selected=active;case .person(let id):selected=active.intersection([id])}
        if key.hasPrefix("cash:") {return selected.contains(String(key.dropFirst(5))) ? 1:0}
        return (f.assignments[key] ?? []).filter{selected.contains($0.personID)}.map(\.percent).reduce(0,+)/100
    }
    static func links(_ p:Portfolio)->[String:ReceiptPolicy] {Dictionary(p.journeyState.receipts.map{($0.id,$0)},uniquingKeysWith:{$1})}
    static func entryAsset(_ e:CashEntry,policies:[String:ReceiptPolicy])->String? {policies["entry:"+e.id.uuidString]?.assetID ?? e.propertyID.map{"property:"+$0.uuidString}}
    static func passive(_ e:CashEntry,policies:[String:ReceiptPolicy],portfolio:Portfolio)->Bool {
        if let policy=policies["entry:"+e.id.uuidString] {return policy.nature == .passive}
        return e.propertyID != nil && portfolio.wealthState.properties.first{$0.id==e.propertyID}?.purpose != "Moradia"
    }
    static func recurringIncomeAssetIDs(_ p: Portfolio, policies: [String: ReceiptPolicy]) -> Set<String> {
        Set(p.wealthState.entries.compactMap { entry in
            guard entry.recurring, !entry.isExpense, passive(entry, policies: policies, portfolio: p) else { return nil }
            return entryAsset(entry, policies: policies)
        })
    }
    public static func hasRecurringIncome(_ p:Portfolio,assetID:String)->Bool {
        recurringIncomeAssetIDs(p, policies: links(p)).contains(assetID)
    }
    /// Normalize the canonical portfolio before selecting an owner: no fallback rent in another scope.
    public static func streams(_ p:Portfolio,at date:Date)->[RecurringIncomeStream] {
        let policies=links(p)
        let recurring = recurringIncomeAssetIDs(p, policies: policies)
        let properties=Dictionary(p.wealthState.properties.map{("property:"+$0.id.uuidString,$0)},uniquingKeysWith:{$1})
        var result:[RecurringIncomeStream]=[]
        for e in p.wealthState.entries where e.recurring && e.date<=date && (e.endDate==nil || e.endDate!>=date) && passive(e,policies:policies,portfolio:p) {
            let asset=entryAsset(e,policies:policies)
            if !e.isExpense,let key=asset,let property=properties[key],property.purpose=="Aluguel",!property.isRented(on: date) {continue}
            result.append(.init(assetID:asset,ownershipKey:"entry:"+e.id.uuidString,amount:e.monthlyAmount,isExpense:e.isExpense,isFinancial:asset?.hasPrefix("position:")==true,isRental:asset?.hasPrefix("property:")==true))
        }
        for property in p.wealthState.properties where property.isRented(on: date) && property.rentalAmount>0 {
            let key="property:"+property.id.uuidString
            // Explicit recurring receipts have their own allocations and term. Never add the contract again.
            if recurring.contains(key) {continue}
            result.append(.init(assetID:key,ownershipKey:key,amount:property.rentalAmount*property.ownership/100,isExpense:false,isFinancial:false,isRental:true))
        }
        return result
    }
    /// Financial distributions are already represented by capital × the assumed income rate.
    /// Only external streams (e.g. rent) offset the income that financial capital must provide.
    public static func externalMonthly(_ p:Portfolio,at date:Date)->Decimal {
        let policies=Dictionary(p.journeyState.assets.map{($0.id,$0)},uniquingKeysWith:{$1})
        return streams(p,at:date).filter{!$0.isFinancial}.reduce(0) {sum,stream in
            if !stream.isExpense,let key=stream.assetID,policies[key]?.participatesInPlan == false {return sum}
            return sum+stream.amount*(stream.isExpense ? -1:1)
        }
    }
    public static func overview(_ raw:Portfolio,scope:FamilyScope,now:Date=Date())->PassiveIncomeOverview {
        let p = JourneyEngine.scoped(raw, scope)
        let wealth = JourneyEngine.assets(p, selectedOwners: JourneyEngine.ownerIDs(raw, scope: scope), now: now)
        return overview(raw, scope: scope, now: now, wealth: wealth)
    }
    static func overview(_ raw: Portfolio, scope: FamilyScope, now: Date, wealth: WealthSummary) -> PassiveIncomeOverview {
        let month=JourneyEngine.monthStart(now),start=JourneyEngine.calendar.date(byAdding:.month,value:-12,to:month)!,end=JourneyEngine.calendar.date(byAdding:.day,value:-1,to:month)!
        let receipts=JourneyEngine.receipts(raw).filter{$0.received && !$0.isExpense && $0.nature == .passive && $0.date>=start && $0.date<month}
        let normalized=streams(raw,at:now)
        let receivedByAsset = Dictionary(grouping: receipts.compactMap { receipt in receipt.assetID.map { ($0, receipt) } }, by: \.0)
        let recurringIDs = recurringIncomeAssetIDs(raw, policies: links(raw))
        let streamsByAsset = Dictionary(grouping: normalized.filter { !$0.isExpense }, by: \.assetID)
        let properties = Dictionary(raw.wealthState.properties.map { ("property:" + $0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        let annualCoverage = JourneyEngine.coverage(raw, scope: scope, from: start, through: end)
        let kinds=Dictionary(raw.positions.map{("position:"+$0.id,IncomeAssetKind.classify($0))},uniquingKeysWith:{$1})
        var rows:[PassiveAsset]=[],papers:Decimal=0,rents:Decimal=0,partial=false,known=false
        for asset in wealth.assets {
            let allocations=raw.family?.assignments[asset.id] ?? []
            let ownership=allocations.map{s in "\(raw.family?.people.first{$0.id==s.personID}?.name ?? "Integrante") \(FinancialFormat.number(s.percent))%"}.joined(separator:" · ")
            var monthly:Decimal?,method="Não compõe a renda recorrente",rowPartial=false
            if asset.purpose == .distributes {
                let recurring = streamsByAsset[asset.id, default: []]
                if asset.isFinancial && !asset.isCash {
                    if recurringIDs.contains(asset.id) {
                        monthly=recurring.reduce(0){$0+$1.amount*weight(raw,key:$1.ownershipKey,scope:scope)};method="Renda periódica informada"
                    } else {
                        let observed = (receivedByAsset[asset.id] ?? []).map(\.1)
                        if !observed.isEmpty || annualCoverage {
                            monthly=observed.reduce(0){$0+($1.amount ?? 0)*weight(raw,key:$1.id,scope:scope)}/12
                        }
                        method="Proventos recebidos em 12 meses ÷ 12"
                        if !annualCoverage || observed.contains(where:{$0.amount==nil}) {partial=true;rowPartial=true}
                    }
                    papers += monthly ?? 0
                } else if !asset.isCash {
                    let property = properties[asset.id]
                    if !recurring.isEmpty || recurringIDs.contains(asset.id) || property?.occupied==false {monthly=recurring.reduce(0){$0+$1.amount*weight(raw,key:$1.ownershipKey,scope:scope)}}
                    method=recurringIDs.contains(asset.id) ? "Lançamentos recorrentes vinculados":"Aluguel mensal informado × participação"
                    rents += monthly ?? 0
                }
                if monthly==nil {partial=true;rowPartial=true}else{known=true}
                if asset.value==nil {partial=true}
            }
            rows.append(.init(asset:asset,monthlyIncome:monthly,method:method,isJoint:allocations.count>1,ownership:ownership,kind:kinds[asset.id] ?? (asset.id.hasPrefix("property:") ? .properties:.other),incomeIsPartial:rowPartial))
        }
        let assetIDs=Set(wealth.assets.map(\.id))
        let others=normalized.filter{!$0.isExpense && ($0.assetID==nil || !$0.assetID!.hasPrefix("position:") && !$0.assetID!.hasPrefix("property:"))}.reduce(Decimal.zero){$0+$1.amount*weight(raw,key:$1.ownershipKey,scope:scope)}
        let costs=normalized.filter{$0.isExpense && ($0.assetID==nil || assetIDs.contains($0.assetID!))}.reduce(Decimal.zero){$0+$1.amount*weight(raw,key:$1.ownershipKey,scope:scope)}
        return .init(assets:rows,paperMonthly:papers,rentMonthly:rents,otherMonthly:others,monthlyCosts:costs,productiveValue:wealth.productiveBase,productiveMonthlyIncome:rows.filter{$0.asset.purpose == .distributes}.compactMap(\.monthlyIncome).reduce(0,+),isPartial:partial || wealth.assets.contains{$0.purpose == .unknown},hasKnownIncome:known || others != 0 || wealth.assets.allSatisfy{$0.purpose != .distributes && $0.purpose != .unknown},annualStart:start,annualEnd:end)
    }
}
