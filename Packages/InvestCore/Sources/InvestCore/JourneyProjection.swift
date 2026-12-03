import Foundation

public struct JourneyProjection:Sendable {
    public var capitalNow:Double
    public var requiredAtGoal:Double
    public var projectedAtGoal:Double
    public var desiredDate:Date
    public var plannedDate:Date
    public var estimatedDate:Date?
    public var incomeGoal:Decimal
    public var monthlyConfigured:Double
    public var additionalMonthly:Double
    public var points:[JourneyPoint]
    public var monthlyPoints:[JourneyPoint]
    public var feasible:Bool
    public var consumesPrincipal:Bool
    public var referenceDate:Date
    public var currentIncomeCapacity:Double
    public var capitalPartial:Bool
    public var externalMonthlyIncome:[Date:Decimal]
    public var progress:Double {requiredAtGoal>0 ? max(0,capitalNow/requiredAtGoal):1}
    public var gapNow:Double {max(0,requiredAtGoal-capitalNow)}
    public var gapAtGoal:Double {max(0,requiredAtGoal-projectedAtGoal)}
    public var firstCapitalShortfall:Date? {monthlyPoints.first{$0.capital < -0.01}?.date}

    /// Estimated passive income available to fund the goal, after eligible external costs.
    /// Financial distributions are represented by the assumed yield on the remaining capital.
    public func estimatedMonthlyIncome(at point: JourneyPoint) -> Decimal {
        max(0, Decimal(max(0, point.incomeCapacity)) + (externalMonthlyIncome[point.date] ?? 0))
    }
}
public enum JourneyProjectionEngine {
    private struct Person {var target:Date;var final:Date;var contribution:Double;var support:Double}
    private struct InputFingerprint:Encodable {var plan:LifePlan?;var people:[FamilyPerson];var calculationVersion=2}
    public static func fingerprint(_ p:Portfolio)->String {
        let members=(p.family?.people ?? []).filter{!$0.inactive && $0.participatesInPlan}.sorted{$0.id<$1.id}
        var plan=p.wealthState.plan;plan?.budget=[];plan?.dependents=[]
        return FamilyCodec.hash((try? FamilyCodec.encode(InputFingerprint(plan:plan,people:members))) ?? Data())
    }
    public static func project(_ original:Portfolio,now:Date=Date(),estimateDate:Bool=true)->JourneyProjection? {
        guard let plan=original.wealthState.plan,plan.confirmed,plan.monthlyGoal>0,plan.realReturn > -100,plan.realReturn<=50,plan.realIncomeRate>0,plan.realIncomeRate<=30,plan.inflation > -100,plan.inflation<=100,(plan.withdrawals || plan.realReturn>=plan.realIncomeRate) else{return nil}
        let c=JourneyEngine.calendar,start=JourneyEngine.monthStart(now)
        var people:[Person]=[]
        if let f=original.family {
            for p in f.people where !p.inactive && p.participatesInPlan {
                guard let birth=p.birthDate,birth<=now,p.targetAge>=18,p.targetAge<p.finalAge,p.finalAge<=120,p.monthlyContribution>=0,p.householdSupport>=0,let target=c.date(byAdding:.year,value:p.targetAge,to:birth),let final=c.date(byAdding:.year,value:p.finalAge,to:birth) else{return nil}
                people.append(.init(target:JourneyEngine.monthStart(target),final:JourneyEngine.monthStart(final),contribution:FinancialFormat.double(p.monthlyContribution),support:FinancialFormat.double(p.householdSupport)))
            }
        }else{
            guard plan.birthDate<=now,plan.targetAge>0,plan.targetAge<plan.finalAge,plan.finalAge<=120,plan.monthlyContribution>=0,let target=c.date(byAdding:.year,value:plan.targetAge,to:plan.birthDate),let final=c.date(byAdding:.year,value:plan.finalAge,to:plan.birthDate) else{return nil}
            people=[.init(target:JourneyEngine.monthStart(target),final:JourneyEngine.monthStart(final),contribution:FinancialFormat.double(plan.monthlyContribution),support:0)]
        }
        guard !people.isEmpty,let last=people.map(\.target).max(),let final=people.map(\.final).max(),final>now else{return nil}
        let p=original.family==nil ? original:FamilyGoalEngine.planningPortfolio(original)
        let wealth=JourneyEngine.assets(p, now: now)
        let eligible=wealth.assets.filter{$0.isFinancial && $0.participatesInPlan}
        guard eligible.allSatisfy({$0.value != nil}) else{return nil}
        let capital=max(0,FinancialFormat.double(eligible.compactMap(\.value).reduce(0,+)-p.wealthState.liabilities.filter{$0.propertyID==nil}.map(\.balance).reduce(0,+)))
        let months=c.dateComponents([.month],from:start,to:final).month ?? 0
        guard (1...1440).contains(months) else{return nil}
        let goalIndex=max(0,c.dateComponents([.month],from:start,to:max(start,last)).month ?? 0)
        guard goalIndex<months else{return nil}
        let r=pow(1+plan.realReturn/100,1/12.0)-1,y=pow(1+plan.realIncomeRate/100,1/12.0)-1
        guard r.isFinite,y.isFinite,y>0 else{return nil}
        let dates=(0...months).map{c.date(byAdding:.month,value:$0,to:start)!}
        let firstFraction=max(0,min(1,dates[1].timeIntervalSince(now)/dates[1].timeIntervalSince(start)))
        var baseNeeds:[Double]=[]
        var externalIncome:[Date:Decimal]=[:]
        for m in 0..<months {
            let date=m==0 ? now:dates[m]
            let income=PassiveIncomeEngine.externalMonthly(p,at:date)
            externalIncome[date]=income
            baseNeeds.append(max(0,FinancialFormat.double(plan.monthlyGoal-income)))
        }
        externalIncome[final]=PassiveIncomeEngine.externalMonthly(p,at:final)
        var requirements=Array(repeating:0.0,count:months+1)
        for m in (0..<months).reversed() {
            requirements[m]=plan.withdrawals ? (baseNeeds[m]+requirements[m+1])/(1+r):max(baseNeeds[m]/y,requirements[m+1])
        }
        let already=FinancialFormat.double(JourneyEngine.netContributions(p,from:start,to:now))
        func simulate(goal:Int,extra:Double=0,collect:Bool=false)->(capital:Double,minimum:Double,points:[JourneyPoint]) {
            let delay=goal-goalIndex
            let targets=people.map {person -> Date in
                if person.target<=start {return start}
                return max(start,c.date(byAdding:.month,value:delay,to:person.target)!)
            }
            let first=targets.min()!
            var value=capital,minimum=capital,atGoal=capital,points:[JourneyPoint]=[]
            for m in 0..<months {
                let date=dates[m]
                if m==goal {atGoal=value}
                let configured=zip(people,targets).filter{date<$0.1 && date<$0.0.final}.reduce(0.0){$0+$1.0.contribution}
                var contribution=max(0,configured-(m==0 ? already:0))
                if m<goal {contribution += extra}
                let support=zip(people,targets).filter{date<$0.1 && date<$0.0.final}.reduce(0.0){$0+$1.0.support}
                let need=date>=first ? max(0,baseNeeds[m]-support):0
                if collect {points.append(.init(date:m==0 ? now:date,capital:value,required:requirements[m],contribution:contribution,incomeCapacity:value*y))}
                let fraction=m==0 ? firstFraction:1
                value=value*pow(1+r,fraction)+contribution-need*fraction
                minimum=min(minimum,value)
            }
            if collect {points.append(.init(date:final,capital:value,required:0,contribution:0,incomeCapacity:value*y))}
            return (atGoal,minimum,points)
        }
        let actual=simulate(goal:goalIndex,collect:true)
        let required=requirements[goalIndex]
        func adequate(_ simulation:(capital:Double,minimum:Double,points:[JourneyPoint]),goal:Int)->Bool {simulation.capital+0.01>=requirements[goal] && simulation.minimum >= -0.01}
        let feasible=adequate(actual,goal:goalIndex)
        var additional=0.0
        if !feasible,goalIndex>0 {
            var low=0.0,high=1.0
            while high<1e12 && !adequate(simulate(goal:goalIndex,extra:high),goal:goalIndex) {high *= 2}
            if high<1e12 {for _ in 0..<48 {let mid=(low+high)/2;if adequate(simulate(goal:goalIndex,extra:mid),goal:goalIndex) {high=mid}else{low=mid}};additional=high}
        }
        var estimated:Date?
        if estimateDate {
            for m in 0..<months {
                // Reaching the goal later assumes continuing the configured contributions until that date.
                if adequate(simulate(goal:m),goal:m) {estimated=max(now,dates[m]);break}
            }
        }
        let allPoints=actual.points
        var annual:[JourneyPoint]=[]
        for point in allPoints {
            if point.date==now || c.component(.month,from:point.date)==1 || c.isDate(point.date,inSameDayAs:max(now,last)) {annual.append(point)}
        }
        if let last=allPoints.last,!annual.contains(where:{$0.date==last.date}) {annual.append(last)}
        guard actual.capital.isFinite,required.isFinite,capital.isFinite,abs(actual.capital)<1e30,required<1e30 else{return nil}
        let configured=people.filter{$0.target>start}.map(\.contribution).reduce(0,+)
        return .init(capitalNow:capital,requiredAtGoal:required,projectedAtGoal:actual.capital,desiredDate:max(now,last),plannedDate:last,estimatedDate:estimated,incomeGoal:plan.monthlyGoal,monthlyConfigured:configured,additionalMonthly:additional,points:annual,monthlyPoints:allPoints,feasible:feasible,consumesPrincipal:plan.withdrawals,referenceDate:now,currentIncomeCapacity:capital*y,capitalPartial:wealth.isPartial,externalMonthlyIncome:externalIncome)
    }
    public static func recordBaselineIfNeeded(before:Portfolio,after:inout Portfolio,now:Date=Date()) {
        let key=fingerprint(after)
        guard after.wealthState.plan?.confirmed == true,(fingerprint(before) != key || !after.journeyState.baselines.contains(where:{$0.planFingerprint==key})),let report=project(after,now:now,estimateDate:false) else{return}
        var state=after.journeyState;state.baselines.append(.init(fingerprint:key,report:report,date:now));after.journeyState=state
    }
}
