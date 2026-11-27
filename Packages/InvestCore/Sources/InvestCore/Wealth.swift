import Foundation

public struct Dependent: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var name = "Dependente"
    public var birthDate = Date()
    public var monthlyCost: Decimal = 0
    public var supportUntilAge = 24
    public var phases: [DependentPhase] = []
    public var budget:[BudgetItem]?
    public var birthDateConfirmed:Bool?
    public init() {}
}
public struct LifePlan: Codable, Sendable {
    public var birthDate = Calendar.current.date(byAdding: .year, value: -35, to: Date())!
    public var targetAge = 60
    public var finalAge = 100
    public var monthlyGoal: Decimal = 5000
    public var monthlyContribution: Decimal = 1000
    public var realReturn = 4.0
    public var realIncomeRate = 3.0
    public var inflation = 4.0
    public var withdrawals = false
    public var confirmed = false
    public var dependents: [Dependent] = []
    public var budget: [BudgetItem] = []
    public init() {}
}
public struct PropertyAsset: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var kind = "Imóvel"
    public var purpose = "Aluguel"
    public var occupied = true
    public var rentalAmount: Decimal = 0
    public var leaseStart: Date?
    public var leaseEnd: Date?
    public var dueDay = 5
    public var adjustment = "Sem reajuste definido"
    public var chargesPaidBy = "Proprietário"
    public var value: Decimal = 0
    public var ownership: Decimal = 100
    public var asOf = Date()
    public init() {}
    public func leaseIncludes(_ date: Date) -> Bool {
        let calendar = JourneyEngine.calendar
        let day = calendar.startOfDay(for: date)
        if let leaseStart, day < calendar.startOfDay(for: leaseStart) { return false }
        if let leaseEnd, day > calendar.startOfDay(for: leaseEnd) { return false }
        return true
    }

    public func isRented(on date: Date) -> Bool {
        purpose == "Aluguel" && occupied && leaseIncludes(date)
    }

    public var ownedValue: Decimal { value * ownership / 100 }
}
public struct Liability: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var balance: Decimal = 0
    public var asOf = Date()
    public var propertyID: UUID?
    public init() {}
}
public struct CashEntry: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var amount: Decimal = 0
    public var date = Date()
    public var isExpense = false
    public var received = false
    public var recurring = false
    public var annual = false
    public var endDate: Date?
    public var propertyID: UUID?
    public init() {}
    public var monthlyAmount: Decimal { annual ? amount / 12 : amount }
}
public struct WealthState: Codable, Sendable {
    public var plan: LifePlan?
    public var properties: [PropertyAsset] = []
    public var liabilities: [Liability] = []
    public var entries: [CashEntry] = []
    public var journal: [ImportChange] = []
    public var costEvents: [CostEvent] = []
    public init() {}
}
extension Portfolio {
    public var wealthState: WealthState { get { wealth ?? WealthState() } set { wealth = newValue } }
    public var netWorth: Decimal { total + wealthState.properties.map(\.ownedValue).reduce(0,+) - wealthState.liabilities.map(\.balance).reduce(0,+) }
    public var investableCapital: Decimal { max(0, total - wealthState.liabilities.filter { $0.propertyID == nil }.map(\.balance).reduce(0,+)) }
}
public enum IncomeEngine {
    public static func isIncome(_ movement: Movement) -> Bool {
        let description=B3Importer.normalize(movement.description)
        return movement.kind == .income && !["amortiza","resgate","devolucao de capital","provision","previst"].contains(where:description.contains)
    }
    public static func actual(_ portfolio: Portfolio, month: Date, expenses: Bool = false) -> Decimal {
        let calendar = MarketClient.brazilCalendar
        let imported = expenses ? Decimal.zero : portfolio.movements.filter { isIncome($0) && calendar.isDate($0.date, equalTo: month, toGranularity: .month) }.compactMap(\.amount).reduce(0,+)
        return imported + portfolio.wealthState.entries.filter { $0.received && $0.isExpense == expenses && calendar.isDate($0.date, equalTo: month, toGranularity: .month) }.map(\.amount).reduce(0,+)
    }
    public static func recurring(_ portfolio: Portfolio, at date: Date = Date()) -> Decimal {
        portfolio.wealthState.entries.filter { $0.recurring && $0.date <= date && ($0.endDate == nil || $0.endDate! >= date) }.map { $0.monthlyAmount * ($0.isExpense ? -1 : 1) }.reduce(0,+)
    }
}
public struct ProjectionResult: Sendable {
    public var projected: Double
    public var required: Double
    public var requiredContribution: Double
    public var years: Double
    public var annualPoints: [Double]
}
public enum GoalProjectionEngine {
    public static func project(_ plan: LifePlan, capital: Decimal, recurring: Decimal, entries: [CashEntry] = [], now: Date = Date()) -> ProjectionResult? {
        let c = MarketClient.brazilCalendar
        guard plan.confirmed, plan.birthDate <= now, plan.targetAge > 0, plan.targetAge < plan.finalAge,
              plan.finalAge <= 120, plan.monthlyGoal > 0, plan.monthlyContribution >= 0,
              plan.realReturn > -100, plan.realReturn <= 50, plan.realIncomeRate > 0, plan.realIncomeRate <= 30,
              plan.inflation > -100, plan.inflation <= 100,
              (plan.withdrawals || plan.realIncomeRate <= plan.realReturn),
              let target = c.date(byAdding: .year, value: plan.targetAge, to: plan.birthDate),
              let end = c.date(byAdding: .year, value: plan.finalAge, to: plan.birthDate) else { return nil }
        let months = max(0, c.dateComponents([.month], from: now, to: target).month ?? 0)
        let duration = max(1, c.dateComponents([.month], from: max(now,target), to: end).month ?? 0)
        let rate = pow(1 + plan.realReturn / 100, 1/12.0) - 1
        let incomeRate = pow(1 + plan.realIncomeRate / 100, 1/12.0) - 1
        func need(_ offset: Int) -> Double {
            let date = c.date(byAdding: .month, value: offset, to: max(now,target))!
            let recurringAtDate = entries.isEmpty ? recurring : entries.filter { $0.recurring && $0.date <= date && ($0.endDate == nil || $0.endDate! >= date) }.map { $0.monthlyAmount * ($0.isExpense ? -1 : 1) }.reduce(0,+)
            return max(0,FinancialFormat.double(plan.monthlyGoal - recurringAtDate))
        }
        var required = 0.0
        if plan.withdrawals {
            for m in 1...duration { required += need(m) / pow(1+rate,Double(m)) }
        } else {
            required = (0..<duration).map(need).max()! / incomeRate
        }
        let factor = pow(1+rate,Double(months))
        let annuity = abs(rate) < 1e-12 ? Double(months) : (factor-1)/rate
        let start = FinancialFormat.double(capital), contribution = FinancialFormat.double(plan.monthlyContribution)
        let projected = start*factor + contribution*annuity
        var points = [start]; var value = start
        for m in 0..<months { value = value*(1+rate)+contribution; if (m+1)%12 == 0 || m+1 == months { points.append(value) } }
        guard required.isFinite, projected.isFinite, required < 1e30, abs(projected) < 1e30 else { return nil }
        return .init(projected: projected, required: required, requiredContribution: annuity > 0 ? max(0,(required-start*factor)/annuity) : 0, years: Double(months)/12, annualPoints: points)
    }
}
public struct CostBasisResult: Sendable {
    public var quantity: Decimal = 0
    public var cost: Decimal = 0
    public var issues: [String] = []
    public var average: Decimal? { issues.isEmpty && quantity > 0 ? cost / quantity : nil }
}
public enum CostBasisEngine {
    public static func calculate(symbol: String, movements: [Movement], openingQuantity: Decimal = 0, openingCost: Decimal? = nil) -> CostBasisResult {
        var result = CostBasisResult(quantity: openingQuantity, cost: openingCost ?? 0)
        if openingQuantity > 0 && openingCost == nil { result.issues.append("Custo inicial ausente") }
        let rows = movements.filter { $0.symbol == symbol }.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
        let days = Dictionary(grouping: rows, by: { MarketClient.brazilCalendar.startOfDay(for: $0.date) })
        if days.values.contains(where: { day in day.contains { $0.kind == .buy } && day.contains { $0.kind == .sell } }) { result.issues.append("Compras e vendas no mesmo dia exigem conciliação") }
        for row in rows {
            switch row.kind {
            case .buy:
                guard row.quantity > 0, let amount = row.amount, amount >= 0 else { result.issues.append("Compra sem quantidade ou custo válido"); continue }
                result.quantity += row.quantity; result.cost += amount
            case .sell:
                guard row.quantity > 0, row.quantity <= result.quantity else { result.issues.append("Venda sem estoque suficiente; informe o saldo inicial"); continue }
                result.cost -= result.cost/result.quantity*row.quantity; result.quantity -= row.quantity
            case .income: break
            case .transfer, .other: result.issues.append("Revisar evento: \(row.description)")
            }
        }
        result.issues = Array(Set(result.issues)).sorted()
        return result
    }
}
public enum BenchmarkEngine {
    public static func compound(_ percentages: [Decimal]) -> Decimal { percentages.reduce(1) { $0*(1+$1/100) } - 1 }
    public static func dietz(start: Decimal, end: Decimal, flows: [(amount: Decimal, weight: Decimal)]) -> Decimal? {
        let denominator = start + flows.map { $0.amount*$0.weight }.reduce(0,+)
        guard denominator > 0, flows.allSatisfy({ $0.weight >= 0 && $0.weight <= 1 }) else { return nil }
        return (end-start-flows.map(\.amount).reduce(0,+))/denominator
    }
}
extension MarketClient {
    public func benchmark(series: Int, from start: Date, to end: Date) async throws -> [IndicatorPoint] {
        let calendar=Self.brazilCalendar
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        guard startDay < endDay else { return [] }
        var cursor = startDay
        var queryEnd = endDay
        if series == 433 {
            guard let firstMonth = calendar.dateInterval(of: .month, for: startDay),
                  let endMonth = calendar.dateInterval(of: .month, for: endDay) else { return [] }
            cursor = startDay == firstMonth.start ? firstMonth.start : firstMonth.end
            queryEnd = calendar.date(byAdding: .day, value: -1, to: endMonth.start)!
            guard cursor <= queryEnd else { return [] }
        }
        var points:[IndicatorPoint]=[]
        let f=DateFormatter(); f.dateFormat="dd/MM/yyyy"; f.timeZone=calendar.timeZone
        while cursor <= queryEnd {
            let limit=min(queryEnd,calendar.date(byAdding:.year,value:5,to:cursor)!)
            var url=URLComponents(string:"https://api.bcb.gov.br/dados/serie/bcdata.sgs.\(series)/dados")!
            url.queryItems=[.init(name:"formato",value:"json"),.init(name:"dataInicial",value:f.string(from:cursor)),.init(name:"dataFinal",value:f.string(from:limit))]
            points += try Self.decodeSGS(try await get(url.url!, allowEmptySGS: series == 433 || series == 12), now: Date(), allowEmpty: true)
            cursor=calendar.date(byAdding:.day,value:1,to:limit)!
        }
        return points.filter { point in
            if series != 433 { return point.date > startDay && point.date <= endDay }
            guard let interval=calendar.dateInterval(of:.month,for:point.date) else { return false }
            return interval.start >= startDay && interval.end <= endDay
        }.sorted { $0.date < $1.date }
    }
}
public enum CostEventKind: String, Codable, CaseIterable, Sendable { case review, opening, buy, sell, transfer, split, bonus, amortization }
public struct CostEvent: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var sourceID: String?
    public var symbol = ""
    public var date = Date()
    public var kind = CostEventKind.buy
    public var quantity: Decimal = 0
    public var amount: Decimal = 0
    public var fees: Decimal = 0
    public init() {}
}
extension CostBasisEngine {
    public static func reconciled(symbol: String, portfolio: Portfolio) -> CostBasisResult {
        let adjustments=portfolio.wealthState.costEvents.filter { $0.symbol == symbol }
        let overridden=Set(adjustments.compactMap(\.sourceID))
        let opening=adjustments.filter { $0.kind == .opening }.max { $0.date < $1.date }
        let rows=portfolio.movements.filter { $0.symbol == symbol && !overridden.contains($0.id) && (opening == nil || $0.date > opening!.date) }
        var events=adjustments.filter { $0.kind != .opening && (opening == nil || $0.date > opening!.date) }
        var issues:[String]=[]
        for row in rows {
            if row.kind == .income { continue }
            guard row.kind == .buy || row.kind == .sell,let amount=row.amount else { issues.append("Revisar \(row.description) em \(row.date.formatted(date:.numeric,time:.omitted))"); continue }
            var e=CostEvent();e.sourceID=row.id;e.symbol=symbol;e.date=row.date;e.quantity=row.quantity;e.amount=amount;e.kind=row.kind == .buy ? .buy : .sell;events.append(e)
        }
        var result=CostBasisResult(quantity:opening?.quantity ?? 0,cost:opening?.amount ?? 0,issues:issues)
        for day in Dictionary(grouping:events,by:{ MarketClient.brazilCalendar.startOfDay(for:$0.date) }).values {
            if day.contains(where:{$0.kind == .buy}) && day.contains(where:{$0.kind == .sell}) { result.issues.append("Compras e vendas no mesmo dia exigem ordem e conciliação; custo fiscal indisponível") }
        }
        for e in events.sorted(by:{$0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date}) {
            guard e.quantity >= 0,e.amount >= 0,e.fees >= 0 else { result.issues.append("Evento com valor inválido");continue }
            switch e.kind {
            case .review: result.issues.append("Evento sem classificação confirmada")
            case .opening: break
            case .buy,.bonus:
                guard e.quantity > 0 else { result.issues.append("Quantidade inválida");continue };result.quantity += e.quantity;result.cost += e.amount+e.fees
            case .sell:
                guard e.quantity > 0,e.quantity <= result.quantity else { result.issues.append("Estoque inicial insuficiente");continue };result.cost -= result.cost/result.quantity*e.quantity;result.quantity -= e.quantity
            case .transfer: break
            case .split:
                guard e.quantity > 0 else { result.issues.append("Fator inválido");continue };result.quantity *= e.quantity
            case .amortization:
                guard e.amount <= result.cost else { result.issues.append("Amortização superior ao custo");continue };result.cost -= e.amount
            }
        }
        let custody=portfolio.positions.filter{$0.symbol == symbol}.map(\.quantity).reduce(0,+)
        if result.quantity != custody { result.issues.append("Quantidade calculada difere da custódia; revise histórico ou saldo inicial") }
        return result
    }
}

public struct DependentPhase: Codable, Identifiable, Sendable {
    public var id=UUID()
    public var startAge=0
    public var endAge=18
    public var monthlyCost:Decimal=0
    public init() {}
}
public struct BudgetItem: Codable, Identifiable, Sendable {
    public var id=UUID()
    public var name=""
    public var monthlyCost:Decimal=0
    public var annualAmount:Decimal?
    public init() {}
}
