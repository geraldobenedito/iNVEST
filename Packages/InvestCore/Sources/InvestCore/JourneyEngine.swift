import Foundation

public enum JourneyEngine {
    public static let calendar=MarketClient.brazilCalendar
    public static func monthStart(_ date:Date)->Date {calendar.dateInterval(of:.month,for:date)!.start}
    public static func ownerIDs(_ p:Portfolio,scope:FamilyScope)->[String]? {
        guard let f=p.family else{return nil}
        switch scope {case .family:return f.people.filter{!$0.inactive}.map(\.id);case .person(let id):return [id]}
    }
    public static func scoped(_ p:Portfolio,_ scope:FamilyScope)->Portfolio {
        switch scope {case .family:return FamilyLedger.projection(p,personID:nil);case .person(let id):return FamilyLedger.projection(p,personID:id)}
    }
    public static func owners(_ p:Portfolio,key:String)->[String] {p.family?.assignments[key]?.map(\.personID) ?? []}
    public static func receipts(_ p:Portfolio)->[IncomeReceipt] {
        let policies=Dictionary(p.journeyState.receipts.map{($0.id,$0)},uniquingKeysWith:{$1})
        let positionsBySymbol = Dictionary(grouping: p.positions) { $0.symbol.uppercased() }
        var result:[IncomeReceipt]=[]
        for m in p.movements where m.kind == .income || policies["movement:"+m.id] != nil {
            let key="movement:"+m.id,policy=policies["movement:"+m.id]
            let nature=policy?.nature ?? (IncomeEngine.isIncome(m) ? .passive:.capital)
            let who=Set(owners(p,key:key))
            let candidates=(positionsBySymbol[m.symbol.uppercased()] ?? []).filter {position in
                 B3Importer.normalize(position.institution)==B3Importer.normalize(m.institution) && (p.family==nil || !who.isDisjoint(with:owners(p,key:"position:"+position.id)))
            }
            let requested=policy?.assetID ?? (candidates.count==1 ? "position:"+candidates[0].id:nil)
            let link=requested.flatMap {key -> String? in
                if key.hasPrefix("historic:") || p.family==nil {return key}
                return !who.isDisjoint(with:owners(p,key:key)) ? key:nil
            }
            result.append(.init(id:key,name:m.symbol,detail:m.description+" · "+m.institution,date:m.date,amount:m.amount,nature:nature,assetID:link,isExpense:false,received:true,recurring:false,ownerIDs:Array(who).sorted()))
        }
        for e in p.wealthState.entries {
            let key="entry:"+e.id.uuidString,policy=policies["entry:"+e.id.uuidString]
            let property=e.propertyID.flatMap {id in p.wealthState.properties.first{$0.id==id}}
            let nature=policy?.nature ?? (property?.purpose=="Moradia" ? .active:property != nil && (e.isExpense || property?.purpose == "Aluguel") ? .passive:.unknown)
            result.append(.init(id:key,name:e.name,detail:e.isExpense ? "Custo cadastrado":"Recebimento cadastrado",date:e.date,amount:e.amount,nature:nature,assetID:policy?.assetID ?? property.map{"property:"+$0.id.uuidString},isExpense:e.isExpense,received:e.received,recurring:e.recurring,ownerIDs:owners(p,key:key)))
        }
        return result.sorted{$0.date == $1.date ? $0.id<$1.id:$0.date>$1.date}
    }
    public static func assets(_ p:Portfolio,selectedOwners:[String]?=nil, now:Date=Date())->WealthSummary {
        assets(p, selectedOwners: selectedOwners, now: now, receipts: receipts(p))
    }
    private static func assets(_ p: Portfolio, selectedOwners: [String]?, now: Date, receipts: [IncomeReceipt]) -> WealthSummary {
        let policies=Dictionary(p.journeyState.assets.map{($0.id,$0)},uniquingKeysWith:{$1})
        let recurring = PassiveIncomeEngine.recurringIncomeAssetIDs(p, policies: PassiveIncomeEngine.links(p))
        let evidence=Set(receipts.filter{$0.received && !$0.isExpense && $0.nature == .passive}.compactMap(\.assetID))
        var items:[JourneyAsset]=[]
        for position in p.positions {
            let key="position:"+position.id,policy=policies["position:"+position.id]
            items.append(.init(id:key,name:position.symbol+" · "+position.institution,value:position.currentValue,asOf:position.valuationDate,purpose:policy?.purpose ?? PassiveIncomeEngine.suggestedPurpose(position,hasIncome:evidence.contains(key),hasRecurringIncome:recurring.contains(key)),isSuggested:policy==nil,participatesInPlan:policy?.participatesInPlan ?? true,isFinancial:true,isCash:false))
        }
        for property in p.wealthState.properties {
            let key="property:"+property.id.uuidString,policy=policies["property:"+property.id.uuidString]
            let hasIncome=property.rentalAmount>0 || recurring.contains(key) || evidence.contains(key)
            let suggested:AssetPurpose=property.purpose=="Moradia" ? .personal:property.purpose=="Aluguel" ? (property.isRented(on: now) && hasIncome ? .distributes:.accumulates):property.purpose=="Sem receita" ? .accumulates:evidence.contains(key) ? .distributes:.unknown
            items.append(.init(id:key,name:property.name,value:property.ownedValue,asOf:property.asOf,purpose:policy?.purpose ?? suggested,isSuggested:policy==nil,participatesInPlan:policy?.participatesInPlan ?? (suggested == .distributes),isFinancial:false,isCash:false))
        }
        var partial=p.unpricedCount>0
        if let f=p.family {
            let selected=Set(selectedOwners ?? f.people.filter{!$0.inactive}.map(\.id))
            let balances=(p.familyCash ?? []).filter{selected.contains($0.personID)}
            partial = partial || Set(balances.map(\.personID)) != selected
            for balance in balances {
                let key="cash:"+balance.personID
                items.append(.init(id:key,name:"Caixa · "+(f.people.first{$0.id==balance.personID}?.name ?? "Integrante"),value:balance.amount,asOf:balance.confirmedAt,purpose:policies[key]?.purpose ?? .accumulates,isSuggested:policies[key]==nil,participatesInPlan:policies[key]?.participatesInPlan ?? false,isFinancial:true,isCash:true))
            }
        }else if let cash=p.availableCash {
            items.append(.init(id:"cash:solo",name:"Caixa confirmado",value:cash,asOf:p.cashConfirmedAt,purpose:policies["cash:solo"]?.purpose ?? .accumulates,isSuggested:policies["cash:solo"]==nil,participatesInPlan:policies["cash:solo"]?.participatesInPlan ?? false,isFinancial:true,isCash:true))
        }else{partial=true}
        return .init(assets:items,knownGross:items.compactMap(\.value).reduce(0,+),debt:p.wealthState.liabilities.map(\.balance).reduce(0,+),isPartial:partial)
    }
    public static func receiptDigest(_ p:Portfolio,from:Date,through:Date)->String {
        receiptDigest(receipts(p), from: from, through: through)
    }
    private static func receiptDigest(_ receipts: [IncomeReceipt], from: Date, through: Date) -> String {
        let start=calendar.startOfDay(for:from),end=calendar.date(byAdding:.day,value:1,to:calendar.startOfDay(for:through))!
        let rows=receipts.filter{$0.received && $0.date>=start && $0.date<end}.sorted{$0.id<$1.id}.map {r in
            "\(r.id)|\(r.date.timeIntervalSince1970)|\(r.amount.map{NSDecimalNumber(decimal:$0).stringValue} ?? "?")|\(r.isExpense)|\(r.nature.rawValue)|\(r.assetID ?? "?")"
        }
        return FamilyCodec.hash(Data(rows.joined(separator:"\n").utf8))
    }
    public static func coverage(_ raw:Portfolio,scope:FamilyScope,from:Date,through:Date)->Bool {
        let selected=ownerIDs(raw,scope:scope)?.map{Optional($0)} ?? [nil]
        let target=calendar.date(byAdding:.day,value:1,to:calendar.startOfDay(for:through))!
        guard from<=through,!selected.isEmpty else{return false}
        let start = calendar.startOfDay(for: from)
        return selected.allSatisfy {owner in
            let declarations = raw.journeyState.coverage.filter {
                $0.ownerID == owner && $0.from <= $0.through && $0.from < target && $0.through >= start
            }.sorted { $0.from < $1.from }
            guard !declarations.isEmpty else { return false }
            let source=owner.map{FamilyLedger.projection(raw,personID:$0)} ?? raw
            let rows = receipts(source)
            var cursor = start
            for entry in declarations {
                let first=calendar.startOfDay(for:entry.from)
                let last=calendar.date(byAdding:.day,value:1,to:calendar.startOfDay(for:entry.through))!
                if first > cursor { return false }
                guard last > cursor, entry.digest == receiptDigest(rows, from: entry.from, through: entry.through) else { continue }
                cursor = last
                if cursor >= target { return true }
            }
            return false
        }
    }
    /// Uses the monthly contract amount in every month touched by the known term, through today.
    /// The result is an estimate using the saved rate, separate from receipt records.
    public static func contractRentByMonth(_ properties: [PropertyAsset], now: Date,
                                           replacingWith receipts: [IncomeReceipt] = []) -> [Date: Decimal] {
        var confirmedMonths: [String: Set<Date>] = [:]
        for receipt in receipts where receipt.received && receipt.isRentalReceipt && receipt.amount != nil && receipt.date <= now {
            if let key = receipt.assetID { confirmedMonths[key, default: []].insert(monthStart(receipt.date)) }
        }
        let today = calendar.startOfDay(for: now)
        var amounts: [Date: Decimal] = [:]
        for property in properties where property.purpose == "Aluguel" && property.rentalAmount > 0 {
            guard let rawStart = property.leaseStart else { continue }
            let start = calendar.startOfDay(for: rawStart)
            let end = property.leaseEnd.map { calendar.startOfDay(for: $0) }
            guard start <= today, property.occupied || (end.map { $0 < today } ?? false) else { continue }
            let last = min(end ?? today, today)
            guard last >= start else { continue }
            var month = monthStart(start)
            let rate = property.rentalAmount * property.ownership / 100
            let confirmed = confirmedMonths["property:" + property.id.uuidString] ?? []
            while month <= last {
                if !confirmed.contains(month) { amounts[month, default: 0] += rate }
                guard let next = calendar.date(byAdding: .month, value: 1, to: month), next > month else { break }
                month = next
            }
        }
        return amounts
    }

    public static func realizedIncomeHistory(_ receipts: [IncomeReceipt], yearly: Bool, now: Date,
                                             contractRent: [Date: Decimal] = [:]) -> [RealizedIncomePeriod] {
        let component: Calendar.Component = yearly ? .year : .month
        guard let current = calendar.dateInterval(of: component, for: now)?.start else { return [] }
        let earliestMonth = yearly ? current : (calendar.date(byAdding: .month, value: -11, to: current) ?? current)
        var other: [Date: Decimal] = [:]
        var rent: [Date: Decimal] = [:]
        var estimates: [Date: Decimal] = [:]
        for receipt in receipts where receipt.received && receipt.nature == .passive && receipt.date <= now {
            guard let amount = receipt.amount,
                  let start = calendar.dateInterval(of: component, for: receipt.date)?.start,
                  yearly || start >= earliestMonth else { continue }
            if receipt.isRentalReceipt { rent[start, default: 0] += amount }
            else { other[start, default: 0] += receipt.isExpense ? -amount : amount }
        }
        for (month, amount) in contractRent where month <= now && (yearly || month >= earliestMonth) {
            if let start = calendar.dateInterval(of: component, for: month)?.start {
                estimates[start, default: 0] += amount
            }
        }
        let starts: [Date]
        if yearly {
            starts = Set(other.keys).union(rent.keys).union(estimates.keys).union([current]).sorted()
        } else {
            starts = (-11...0).compactMap { calendar.date(byAdding: .month, value: $0, to: current) }
        }
        return starts.map { start in
            let net = other[start] == nil && rent[start] == nil ? nil : (other[start] ?? 0) + (rent[start] ?? 0)
            return RealizedIncomePeriod(start: start, net: net, otherNet: other[start],
                                        rentReceived: rent[start], rentEstimate: estimates[start])
        }
    }

    public static func income(_ raw:Portfolio,scope:FamilyScope,now:Date)->IncomeSummary {
        let p = scoped(raw, scope)
        let rows = receipts(p)
        return income(raw, scope: scope, now: now, rows: rows,
                      wealth: assets(p, selectedOwners: ownerIDs(raw, scope: scope), now: now, receipts: rows))
    }
    private static func income(_ raw: Portfolio, scope: FamilyScope, now: Date,
                               rows: [IncomeReceipt], wealth: WealthSummary) -> IncomeSummary {
        let month=monthStart(now),annualStart=calendar.date(byAdding:.month,value:-12,to:month)!,annualEnd=calendar.date(byAdding:.day,value:-1,to:month)!
        let current=rows.filter{$0.received && $0.date>=month && $0.date<=now}
        let annual=rows.filter{$0.received && $0.date>=annualStart && $0.date<month}
        let passive=current.filter{$0.nature == .passive && !$0.isExpense}
        let previous=annual.filter{$0.nature == .passive && !$0.isExpense}
        let productive=Set(wealth.assets.filter{$0.purpose == .distributes}.map(\.id))
        let currentIDs=Set(wealth.assets.map(\.id))
        func linked(_ r:IncomeReceipt)->Bool {r.assetID.map{currentIDs.contains($0) || $0.hasPrefix("historic:")} ?? false}
        func complete(_ rows:[IncomeReceipt])->Bool {rows.allSatisfy{$0.nature != .unknown && $0.amount != nil && ($0.nature != .passive || $0.isExpense || linked($0))}}
        let rolesComplete=wealth.assets.allSatisfy{$0.purpose != .unknown && $0.value != nil}
        let monthComplete=coverage(raw,scope:scope,from:month,through:now) && complete(current)
        let trailingComplete=coverage(raw,scope:scope,from:annualStart,through:annualEnd) && complete(annual)
        let numerator=passive.filter{$0.assetID.map{productive.contains($0)} ?? false}.compactMap(\.amount).reduce(0,+)
        let annualNumerator=previous.filter{$0.assetID.map{productive.contains($0)} ?? false}.compactMap(\.amount).reduce(0,+)
        let base=wealth.productiveBase
        return .init(month:passive.compactMap(\.amount).reduce(0,+),costs:current.filter{$0.nature == .passive && $0.isExpense}.compactMap(\.amount).reduce(0,+),trailing12:previous.compactMap(\.amount).reduce(0,+),monthRate:monthComplete && rolesComplete && base>0 ? numerator/base*100:nil,annualRate:trailingComplete && rolesComplete && base>0 ? annualNumerator/base*100:nil,monthComplete:monthComplete,trailingComplete:trailingComplete,unlinked:passive.filter{!linked($0)}.count,unknownAmounts:current.filter{$0.amount==nil}.count,unknownNature:rows.filter{$0.nature == .unknown}.count,monthlyRateAmount:numerator,annualRateAmount:annualNumerator,annualStart:annualStart,annualEnd:annualEnd)
    }
    public static func netContributions(_ p:Portfolio,from:Date,to:Date)->Decimal {
        p.journeyState.contributions.filter{$0.date>=from && $0.date<=to && $0.kind != .familyTransfer}.map{$0.amount*($0.kind == .withdrawal ? -1:1)}.reduce(0,+)
    }
    public static func contributionTarget(_ raw:Portfolio,month:Date)->Decimal {
        guard let plan=raw.wealthState.plan else{return 0}
        let end=calendar.date(byAdding:.month,value:1,to:monthStart(month))!
        if let f=raw.family {
            return f.people.filter{!$0.inactive && $0.participatesInPlan}.filter{person in person.birthDate.flatMap{calendar.date(byAdding:.year,value:person.targetAge,to:$0)}.map{$0>=end} ?? false}.map(\.monthlyContribution).reduce(0,+)
        }
        let target=calendar.date(byAdding:.year,value:plan.targetAge,to:plan.birthDate)!
        return target>=end ? plan.monthlyContribution:0
    }
    public static func dashboard(_ raw:Portfolio,scope:FamilyScope,now:Date=Date(),includeLegacyProjection:Bool=true)->JourneyDashboard {
        let p = scoped(raw, scope)
        let rows = receipts(p)
        let wealth = assets(p, selectedOwners: ownerIDs(raw, scope: scope), now: now, receipts: rows)
        let summary = income(raw, scope: scope, now: now, rows: rows, wealth: wealth)
        let report = includeLegacyProjection ? JourneyProjectionEngine.project(raw, now: now) : nil
        let hasPlan = includeLegacyProjection ? report != nil : raw.wealthState.plan?.confirmed == true
        let planSource=raw.family == nil ? raw:FamilyGoalEngine.planningPortfolio(raw)
        let start=monthStart(now),year=calendar.dateInterval(of:.year,for:now)!.start
        let monthActual=netContributions(planSource,from:start,to:now),yearActual=netContributions(planSource,from:year,to:now)
        let target=contributionTarget(raw,month:now)
        let yearTarget=(0..<12).map{calendar.date(byAdding:.month,value:$0,to:year)!}.map{contributionTarget(raw,month:$0)}.reduce(0,+)
        var actions:[JourneyAction]=[],issues:[String]=[]
        if p.positions.isEmpty && p.wealthState.properties.isEmpty {actions.append(.init(id:"import",title:"Comece pelo seu patrimônio",detail:"Importe a B3 ou cadastre o que você já construiu.",button:"Trazer patrimônio",destination:.importData))}
        if wealth.isPartial {actions.append(.init(id:"valuation",title:"Complete sua base",detail:"Há avaliação ou caixa desconhecido. Os totais são parciais.",button:"Conferir patrimônio",destination:.classification));issues.append("Patrimônio parcial: avaliações ou caixa não confirmados.")}
        if !hasPlan {actions.append(.init(id:"plan",title:"Dê uma direção ao patrimônio",detail:"Confirme a renda desejada, as datas e as premissas para calcular o caminho.",button:"Configurar plano",destination:.configurePlan))}
        if hasPlan,target>0,monthActual<target {actions.append(.init(id:"contribution",title:"Faltam \(FinancialFormat.money(target-monthActual)) neste mês",detail:"Meta de aporte: \(FinancialFormat.money(target)). Confirme apenas dinheiro novo, não compras ou reinvestimentos.",button:"Confirmar aporte",destination:.contribution))}
        if let report,report.gapAtGoal>0 {
            let detail=report.desiredDate<=now ? "A data planejada já chegou. Revise capital disponível, renda desejada ou uma nova data.":"O cenário pede mais \(FinancialFormat.money(Decimal(report.additionalMonthly))) por mês. Simule antes de mudar o plano."
            actions.append(.init(id:"pace",title:"Reforce o caminho até a data escolhida",detail:detail,button:"Comparar cenários",destination:.plan))
        }
        if wealth.assets.contains(where:{$0.purpose == .unknown}) {actions.append(.init(id:"roles",title:"Identifique o papel dos ativos",detail:"Separe renda distribuída, acumulação e uso pessoal. Falta de provento no arquivo não define a finalidade.",button:"Revisar finalidades",destination:.classification))}
        if !summary.trailingComplete || summary.unlinked>0 || summary.unknownNature>0 {actions.append(.init(id:"coverage",title:"Confira a história da sua renda",detail:"Vínculos e cobertura do extrato permitem mostrar taxas sem transformar informação ausente em zero.",button:"Conferir recebimentos",destination:.coverage))}
        for insight in RadarEngine.insights(p,now:now) where insight.id.hasPrefix("maturity-") {actions.append(.init(id:insight.id,title:insight.title,detail:insight.detail,button:"Conferir vencimento",destination:.maturity))}
        if RadarEngine.allocation(p).contains(where:{$0.targetPercent>0 && abs($0.currentPercent-$0.targetPercent)>=5}) {actions.append(.init(id:"allocation",title:"Revise a distribuição dos próximos aportes",detail:"Há classes distantes da sua meta. O desvio não representa caixa livre nem uma ordem de compra.",button:"Ver alocação",destination:.allocation))}
        let fingerprint=JourneyProjectionEngine.fingerprint(raw)
        let baseline=raw.journeyState.baselines.filter{$0.planFingerprint==fingerprint}.max{$0.date<$1.date}
        return .init(wealth:wealth,income:summary,passive:PassiveIncomeEngine.overview(raw,scope:scope,now:now,wealth:wealth),receipts:rows,projection:report,baseline:baseline,monthContribution:monthActual,yearContribution:yearActual,monthTarget:target,yearTarget:yearTarget,actions:actions,issues:issues,now:now)
    }
}
