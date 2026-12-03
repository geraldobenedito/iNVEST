import Foundation

// These types describe local simulations. They are deliberately separate from the shared ledger.
public enum PlanEventKind: String, Codable, CaseIterable, Sendable {
    case rent, sale, redemption, pension
}

public enum PlanStress: String, Codable, CaseIterable, Sendable {
    case vacancy, lowerReturn, lowerDistributions
}

public struct PlanEvent: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public let assetID: String
    public let ownershipKey: String
    public var kind: PlanEventKind
    public var date: Date
    public var atGoal = false
    public var end: Date?
    public var amount: Decimal = 0
    public var housingCost: Decimal = 0

    public init(assetID: String, ownershipKey: String, kind: PlanEventKind, date: Date) {
        self.assetID = assetID
        self.ownershipKey = ownershipKey
        self.kind = kind
        self.date = date
    }
}

public struct PlanScenario: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var monthlyExtra: Decimal = 0
    public var goal: Date?
    public var stress: PlanStress?
    public var events: [PlanEvent] = []
    public init() {}
}

public struct PlanAsset: Identifiable, Sendable {
    public enum Group: String, Sendable { case available, locked, property, outside, debt }
    public var id: String
    public var name: String
    public var value: Decimal?
    public var date: Date?
    public var source: String? = nil
    public var includedValue: Decimal? = nil
    public var group: Group
    public var availability: Date?
    public var ownershipKey: String
    public var isHome = false
    public var eventKinds: [PlanEventKind] = []
}

public struct PlanPeriod: Codable, Identifiable, Sendable {
    public let date: Date
    public let openingWealth: Double
    public let available: Double
    public let locked: Double
    public let outside: Double
    public let property: Double
    public let debt: Double
    public let closingAvailable: Double
    public let closingLocked: Double
    public let closingWealth: Double
    public let contributions: Double
    public let growth: Double
    public let rent: Double
    public let pension: Double
    public let otherIncome: Double
    public let costs: Double
    public let financialIncome: Double
    public let recurringIncome: Double
    public let support: Double
    public let principal: Double
    public let spending: Double
    public let uncovered: Double
    public let conversions: Double
    public let conversionEffect: Double
    public let events: [String]
    public var scheduledCash: Double? = nil
    public var scheduledPrincipal: Double? = nil
    public var id: Date { date }
    public var netWorth: Double { available + locked + outside + property - debt }
    public var fundedSpending: Double { spending + costs - uncovered }
}

public struct StrategicPlanReport: Sendable {
    public let referenceDate: Date
    public let goalDate: Date
    public let incomeGoal: Decimal
    public let periods: [PlanPeriod]
    public let assets: [PlanAsset]
    public let issues: [String]
    public let invalidEvents: [UUID]
    public let requiredAtGoal: Double?
    public let additionalMonthly: Double?
    public let firstViableDate: Date?
    public let plannedMonthly: Decimal
    public let confirmedThisMonth: Decimal
    public let remainingThisMonth: Decimal
    public var firstShortfall: Date? { periods.first { $0.uncovered > 0.01 }?.date }
    public var goalPeriod: PlanPeriod? { period(in: goalDate) }
    public var gapAtGoal: Double? {
        guard let goalPeriod, let requiredAtGoal else { return nil }
        return max(0, requiredAtGoal - goalPeriod.available)
    }
    public var isOnTrack: Bool { issues.isEmpty && firstShortfall == nil }
    public func period(in date: Date) -> PlanPeriod? {
        let month = JourneyEngine.monthStart(date)
        return periods.first { JourneyEngine.monthStart($0.date) == month }
    }
}

public enum StrategicPlanEngine {
    private struct Member {
        let goal: Date
        let end: Date
        let contribution: Double
        let support: Double
    }

    private struct Funds {
        let asset: PlanAsset
        let value: Double
        let release: Int?
    }

    private struct Flow {
        var rent = 0.0
        var other = 0.0
        var costs = 0.0
    }

    private struct Event {
        let value: PlanEvent
        let fixedStart: Int
        let last: Int?
        let title: String
        let holding: Double
        let securedDebt: Double

        func start(goal: Int) -> Int { value.atGoal ? goal : fixedStart }
        var amount: Double { FinancialFormat.double(value.amount) }
    }

    private struct Month {
        var rent = 0.0
        var pension = 0.0
        var other = 0.0
        var costs = 0.0
        var release = 0.0
        var lockedRemoved = 0.0
        var propertyRemoved = 0.0
        var debtRemoved = 0.0
        var conversionEffect = 0.0
        var events: [String] = []
    }

    private struct Run {
        var rows: [PlanPeriod] = []
        var covered = true
    }

    public static func householdKey(_ portfolio: Portfolio) -> String {
        let people = portfolio.family?.people.filter { !$0.inactive }.map(\.id).sorted() ?? []
        return FamilyCodec.hash(Data(people.joined(separator: "|").utf8))
    }

    public static func ownershipKey(_ portfolio: Portfolio, assetID: String) -> String {
        let participants = Set(portfolio.family?.people.filter { !$0.inactive && $0.participatesInPlan }.map(\.id) ?? [])
        let shares = (portfolio.family?.assignments[assetID] ?? []).sorted { $0.personID < $1.personID }
        let signature = shares.map { "\($0.personID):\($0.percent):\(participants.contains($0.personID))" }.joined(separator: "|")
        return FamilyCodec.hash(Data((signature + "|").utf8))
    }

    public static func assets(_ original: Portfolio, now: Date = Date()) -> [PlanAsset] {
        let whole = JourneyEngine.scoped(original, .family)
        let participating = original.family == nil ? original : FamilyGoalEngine.planningPortfolio(original)
        let wealth = JourneyEngine.assets(participating, now: now)
        return assetRows(whole: whole, participating: participating, participatingWealth: wealth, now: now)
    }

    private static func assetRows(whole: Portfolio, participating eligible: Portfolio,
                                  participatingWealth: WealthSummary, now: Date) -> [PlanAsset] {
        let allWealth = whole.family == nil ? participatingWealth : JourneyEngine.assets(whole, now: now)
        let eligibleByID = Dictionary(uniqueKeysWithValues: participatingWealth.assets.map { ($0.id, $0) })
        let positions = Dictionary(uniqueKeysWithValues: eligible.positions.map { ("position:" + $0.id, $0) })
        let properties = Dictionary(uniqueKeysWithValues: eligible.wealthState.properties.map { ("property:" + $0.id.uuidString, $0) })
        let participants = Set(whole.family?.people.filter { !$0.inactive && $0.participatesInPlan }.map(\.id) ?? [])
        return allWealth.assets.map { item in
            let included = eligibleByID[item.id].map { $0.isFinancial ? $0.participatesInPlan : true } ?? false
            let position = positions[item.id]
            let property = properties[item.id]
            let pension = position?.brokerage?.isPrivatePension == true
            let maturity = pension ? nil : position?.maturity.flatMap { $0 > now ? $0 : nil }
            let tradable = item.isCash || position.map { position in
                let market = position.brokerage?.market.uppercased()
                let recognizedMarket = position.isListed || market == "NYSE" || market == "NASDAQ" || position.source == "Demonstração"
                return recognizedMarket && position.quantity > 0 && position.assetClass != .fixedIncome
                    && !pension && position.maturity == nil && (position.loanedQuantity ?? 0) == 0
                    && position.brokerage?.quantityIsReported != false && (position.brokerage?.valueCurrency ?? "BRL") == "BRL"
            } == true
            let shares = (whole.family?.assignments[item.id] ?? []).sorted { $0.personID < $1.personID }
            let signature = shares.map { "\($0.personID):\($0.percent):\(participants.contains($0.personID))" }.joined(separator: "|")
            let propertyScope = property.map { "\($0.ownership)|\($0.purpose)" } ?? ""
            let key = FamilyCodec.hash(Data((signature + "|" + propertyScope).utf8))
            let kinds: [PlanEventKind] = property != nil ? [.rent, .sale] : included && !tradable ? (pension ? [.redemption, .pension] : [.redemption]) : []
            return PlanAsset(id: item.id, name: item.name, value: item.value, date: item.asOf,
                             source: position.map { $0.appliedQuote == nil ? $0.source : "Cotação brapi" }
                                ?? (item.isCash ? "Caixa confirmado" : property != nil ? "Cadastro do imóvel" : nil),
                             includedValue: included ? eligibleByID[item.id]?.value : nil,
                             group: !included ? .outside : property != nil ? .property : tradable ? .available : .locked,
                             availability: tradable ? now : maturity, ownershipKey: key, isHome: property?.purpose == "Moradia",
                             eventKinds: kinds)
        } + whole.wealthState.liabilities.map {
            PlanAsset(id: "liability:" + $0.id.uuidString, name: $0.name, value: $0.balance, date: $0.asOf,
                      source: "Saldo devedor cadastrado", group: .debt, availability: nil, ownershipKey: "")
        }
    }

    public static func project(_ original: Portfolio, scenario: PlanScenario = .init(),
                               now: Date = Date(), estimateDate: Bool = true,
                               retirement: RetirementSettings = .init()) -> StrategicPlanReport? {
        guard let plan = original.wealthState.plan, plan.confirmed, plan.monthlyGoal > 0,
              plan.realReturn > -100, plan.realReturn <= 50, plan.realIncomeRate > 0, plan.realIncomeRate <= 30,
              plan.inflation > -100, plan.inflation <= 100, plan.withdrawals || plan.realReturn >= plan.realIncomeRate,
              !scenario.monthlyExtra.isNaN, scenario.monthlyExtra >= 0 else { return nil }
        let calendar = JourneyEngine.calendar
        let start = JourneyEngine.monthStart(now)
        let p = original.family == nil ? original : FamilyGoalEngine.planningPortfolio(original)
        let whole = JourneyEngine.scoped(original, .family)
        let members: [Member]
        if let family = p.family {
            let people = family.people.filter { !$0.inactive && $0.participatesInPlan }
            guard !people.isEmpty, people.allSatisfy({ $0.targetAge >= 18 }) else { return nil }
            members = people.compactMap {
                member(birth: $0.birthDate, goal: $0.targetAge, end: $0.finalAge,
                       contribution: $0.monthlyContribution, support: $0.householdSupport, now: now)
            }
            guard members.count == people.count else { return nil }
        } else {
            guard let solo = member(birth: plan.birthDate, goal: plan.targetAge, end: plan.finalAge,
                                    contribution: plan.monthlyContribution, support: 0, now: now) else { return nil }
            members = [solo]
        }
        guard let officialGoal = members.map(\.goal).max(), let end = members.map(\.end).max(),
              let count = calendar.dateComponents([.month], from: start, to: end).month,
              (1...1440).contains(count) else { return nil }
        let dates = (0...count).compactMap { calendar.date(byAdding: .month, value: $0, to: start) }
        guard dates.count == count + 1 else { return nil }
        func offset(_ date: Date) -> Int {
            calendar.dateComponents([.month], from: start, to: JourneyEngine.monthStart(date)).month ?? 0
        }
        let officialIndex = offset(officialGoal)
        let goal = max(0, offset(scenario.goal ?? officialGoal))
        guard scenario.goal.map({ offset($0) >= 0 }) ?? true, goal < count else { return nil }
        let annualReturn = plan.realReturn - (scenario.stress == .lowerReturn ? 1 : 0)
        guard annualReturn > -100 else { return nil }
        let rate = pow(1 + annualReturn / 100, 1 / 12.0) - 1
        let incomeRate = max(0, min(rate, pow(1 + plan.realIncomeRate / 100, 1 / 12.0) - 1))
        let firstFraction = max(0, min(1, dates[1].timeIntervalSince(now) / dates[1].timeIntervalSince(start)))
        let participatingWealth = JourneyEngine.assets(p, now: now)
        let assetRows = assetRows(whole: whole, participating: p, participatingWealth: participatingWealth, now: now)
            .sorted { $0.id < $1.id }
        let byAsset = Dictionary(uniqueKeysWithValues: assetRows.map { ($0.id, $0) })
        let positions = Dictionary(uniqueKeysWithValues: p.positions.map { ("position:" + $0.id, $0) })
        let properties = Dictionary(uniqueKeysWithValues: p.wealthState.properties.map { ("property:" + $0.id.uuidString, $0) })
        let reserveByAsset = RetirementIncomeEngine.reserveAmounts(retirement, assets: assetRows, onlyInPlan: true)
        let fundRows = assetRows.compactMap { asset -> Funds? in
            guard asset.group == .locked else { return nil }
            let release = asset.availability.map { maturity in
                // Monthly opening balances can only use funds already matured on their reference date.
                let month = JourneyEngine.monthStart(maturity)
                return offset(month) + (maturity > month ? 1 : 0)
            }
            return Funds(asset: asset, value: FinancialFormat.double((asset.includedValue ?? 0) - (reserveByAsset[asset.id] ?? 0)),
                         release: release)
        }
        let gross = assetRows.reduce(Decimal.zero) { $0 + ($1.group == .debt ? 0 : $1.value ?? 0) }
        let initialProperty = FinancialFormat.double(whole.wealthState.properties.map(\.ownedValue).reduce(0, +))
        let totalDebt = FinancialFormat.double(whole.wealthState.liabilities.map(\.balance).reduce(0, +))
        let unlinkedDebt = FinancialFormat.double(p.wealthState.liabilities.filter { $0.propertyID == nil }.map(\.balance).reduce(0, +))
        let initialFinancial = assetRows.filter { $0.group == .available }.reduce(0) {
            $0 + FinancialFormat.double(($1.includedValue ?? 0) - (reserveByAsset[$1.id] ?? 0))
        }
        let debtReserve = max(0, min(initialFinancial, unlinkedDebt))
        let initialAvailable = max(0, initialFinancial - debtReserve)

        var issues: [String] = []
        let configured = Dictionary(grouping: retirement.payments, by: \.id)
        let scheduled = fundRows.compactMap { fund -> (Funds, Position, PositionPayment)? in
            let id = fund.asset.id
            guard let rows = configured[id], rows.count == 1, let payment = rows.first,
                  RetirementIncomeEngine.matching(payment, asset: fund.asset), let position = positions[id],
                  position.quantity > 0, position.brokerage?.quantityIsReported != false else { return nil }
            let pattern = PaymentPattern.detect(position)
            guard payment.kind == .amortization && pattern.installments == payment.count && payment.interval == 1
                || payment.kind == .coupon && pattern == .coupon && payment.interval == 6 && fund.release != nil
                || payment.kind == .redemption && pattern == .maturity && payment.count == 1
            else { return nil }
            return (fund, position, payment)
        }
        let scheduledIDs = Set(scheduled.map { $0.0.asset.id })
        let genericFunds = fundRows.filter { !scheduledIDs.contains($0.asset.id) }
        let initialLocked = genericFunds.reduce(0) { $0 + $1.value }
        let initialScheduledBalance = scheduled.reduce(0) { $0 + $1.0.value }
        let outside = FinancialFormat.double(gross) - initialAvailable - debtReserve - initialLocked - initialScheduledBalance - initialProperty
        if retirement.reserve.contains(where: { reserveByAsset[$0.id, default: 0] < $0.amount }) {
            issues.append("Confira os recursos da reserva disponíveis para este plano.")
        }
        if configured.keys.contains(where: { !scheduledIDs.contains($0) }) {
            issues.append("Revise os pagamentos vinculados a posições que mudaram ou ficaram fora do plano.")
        }
        struct ScheduledMonth {
            var removal = 0.0
            var growth = 0.0
            var cash = 0.0
            var principal = 0.0
            var earmarked = 0.0
            var events: [String] = []
        }
        var payments = Array(repeating: ScheduledMonth(), count: count)
        for (fund, position, payment) in scheduled {
            let all = RetirementIncomeEngine.dates(for: payment, from: calendar.startOfDay(for: now), through: .distantFuture)
            if all.isEmpty {
                issues.append("Confira as parcelas restantes · " + fund.asset.name)
                continue
            }
            if payment.netPerUnit == nil && payment.useForRetirement {
                issues.append("Informe o valor líquido para contar no plano · " + fund.asset.name)
            }
            let remaining = Double(all.count)
            var couponBalance = fund.value
            var previousIndex = 0
            for (number, date) in all {
                let index = offset(date)
                guard payments.indices.contains(index) else { continue }
                if payment.kind == .coupon, let release = fund.release, index >= release {
                    issues.append("Confira a data de vencimento e os cupons · " + fund.asset.name)
                    break
                }
                let net = FinancialFormat.double((payment.netUnit(at: number) ?? 0) * position.quantity)
                let gross = FinancialFormat.double((payment.grossUnit(at: number) ?? payment.netUnit(at: number) ?? 0) * position.quantity)
                if payment.kind == .coupon {
                    let months = index == previousIndex ? 0 : Double(index - previousIndex) - (previousIndex == 0 ? 1 - firstFraction : 0)
                    let growth = couponBalance * (pow(1 + rate, months) - 1)
                    couponBalance += growth
                    let removal = min(max(0, couponBalance), gross)
                    couponBalance -= removal
                    payments[index].growth += growth
                    payments[index].removal += removal
                    previousIndex = index
                } else {
                    payments[index].removal += fund.value / remaining
                    if payment.useForRetirement { payments[index].principal += net }
                }
                if payment.useForRetirement { payments[index].cash += net }
                else { payments[index].earmarked += net }
                if number == all.first?.0 { payments[index].events.append("Início dos pagamentos · " + fund.asset.name) }
                if number == payment.count - 1 { payments[index].events.append("Último pagamento · " + fund.asset.name) }
            }
            if payment.kind == .coupon, let release = fund.release, payments.indices.contains(release) {
                let months = release == previousIndex ? 0 : Double(release - previousIndex) - (previousIndex == 0 ? 1 - firstFraction : 0)
                let growth = couponBalance * (pow(1 + rate, months) - 1)
                payments[release].growth += growth
                let proceeds = max(0, couponBalance + growth)
                payments[release].removal += proceeds
                if payment.useForRetirement {
                    payments[release].cash += proceeds
                    payments[release].principal += proceeds
                } else { payments[release].earmarked += proceeds }
                payments[release].events.append("Vencimento estimado · " + fund.asset.name)
            }
        }
        let owners = JourneyEngine.ownerIDs(p, scope: .family)
        if participatingWealth.isPartial {
            issues.append("Confira as avaliações e o caixa dos participantes do plano.")
        }
        if assetRows.contains(where: { $0.group == .outside && $0.value == nil }) {
            issues.append("Confira as avaliações dos bens fora do plano.")
        }
        if let allOwners = JourneyEngine.ownerIDs(whole, scope: .family),
           Set((whole.familyCash ?? []).map(\.personID)).union(Set(owners ?? [])) != Set(allOwners) {
            issues.append("O patrimônio da família inclui integrantes com caixa ainda não confirmado.")
        }
        var invalid: [UUID] = []
        var events: [Event] = []
        let duplicates = Dictionary(grouping: scenario.events, by: \.assetID)
        for event in scenario.events {
            guard let asset = byAsset[event.assetID] else {
                invalid.append(event.id)
                continue
            }
            let maturity = event.kind == .redemption ? asset.availability : nil
            let eventMonth = JourneyEngine.monthStart(event.date)
            let isMaturityMonth = maturity.map { $0 > eventMonth && JourneyEngine.monthStart($0) == eventMonth } ?? false
            let fixedStart = offset(eventMonth) + (isMaturityMonth ? 1 : 0)
            let last = event.end.map(offset)
            let first = event.atGoal ? goal : fixedStart
            let property = properties[event.assetID]
            guard !scheduledIDs.contains(asset.id), reserveByAsset[asset.id, default: 0] == 0,
                  asset.eventKinds.contains(event.kind),
                  asset.ownershipKey == event.ownershipKey, asset.includedValue != nil,
                  duplicates[event.assetID]?.count == 1, (0..<count).contains(first),
                  maturity.map({ (event.atGoal ? first == 0 ? now : dates[first] : event.date) >= $0 }) != false,
                  !event.amount.isNaN, !event.housingCost.isNaN, event.amount >= 0, event.housingCost >= 0,
                  last.map({ $0 >= first }) ?? true,
                  property != nil || positions[event.assetID] != nil else {
                invalid.append(event.id)
                continue
            }
            let debt = p.wealthState.liabilities.filter { property != nil && $0.propertyID == property?.id }
                .map(\.balance).reduce(0, +)
            events.append(Event(value: event, fixedStart: fixedStart, last: last, title: asset.name,
                                holding: FinancialFormat.double(property?.ownedValue ?? 0),
                                securedDebt: FinancialFormat.double(debt)))
        }
        if !invalid.isEmpty { issues.append("Revise as ações de bens alterados ou as datas da simulação.") }
        let eventsByAsset = Dictionary(uniqueKeysWithValues: events.map { ($0.value.assetID, $0) })
        for fund in genericFunds where fund.value > 0 && fund.release == nil && eventsByAsset[fund.asset.id] == nil {
            issues.append("Disponibilidade a conferir · " + fund.asset.name)
        }

        let policies = Dictionary(p.journeyState.assets.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        let propertyExpenseKeys = Dictionary(uniqueKeysWithValues: p.wealthState.entries.compactMap { entry in
            entry.propertyID.map { ("entry:" + entry.id.uuidString, "property:" + $0.uuidString) }
        })
        let startDates = p.wealthState.properties.compactMap(\.leaseStart)
            + p.wealthState.entries.filter(\.recurring).map(\.date)
        let changesByMonth = Dictionary(grouping: startDates, by: JourneyEngine.monthStart)
        var recurring = [[String: Flow]]()
        for index in 0..<count {
            if Task.isCancelled { return nil }
            var bySource: [String: Flow] = [:]
            let date = index == 0 ? now : dates[index]
            let candidates = [date] + (changesByMonth[dates[index]] ?? []).filter { $0 > date }
            var seen = Set<String>()
            let streams = candidates.sorted().flatMap { PassiveIncomeEngine.streams(p, at: $0) }
            for stream in streams where (!stream.isFinancial || stream.isExpense) && seen.insert(stream.ownershipKey).inserted {
                if !stream.isExpense, let id = stream.assetID, policies[id]?.participatesInPlan == false { continue }
                let key = (stream.isExpense ? propertyExpenseKeys[stream.ownershipKey] : nil) ?? stream.assetID ?? ""
                let amount = FinancialFormat.double(stream.amount)
                if stream.isExpense { bySource[key, default: Flow()].costs += amount }
                else if stream.isRental { bySource[key, default: Flow()].rent += amount }
                else { bySource[key, default: Flow()].other += amount }
            }
            recurring.append(bySource)
        }
        if scenario.stress == .vacancy, !recurring[goal..<min(goal + 6, count)].contains(where: {
            $0.values.contains(where: { $0.rent > 0 })
        }), !events.contains(where: {
            $0.value.kind == .rent && $0.start(goal: goal) < goal + 6 && ($0.last ?? count) >= goal && $0.amount > 0
        }) {
            issues.append("O teste de vacância precisa de aluguel previsto nos seis meses após o início da meta.")
        }

        func timeline(for goal: Int) -> [Month] {
            var result = Array(repeating: Month(), count: count)
            for index in 0..<count {
                let vacancy = scenario.stress == .vacancy && (goal..<min(goal + 6, count)).contains(index)
                for assetID in recurring[index].keys.sorted() {
                    guard let flow = recurring[index][assetID] else { continue }
                    let event = eventsByAsset[assetID]
                    let at = event?.start(goal: goal) ?? count
                    if event?.value.kind == .sale && index >= at { continue }
                    let replacesRent = event?.value.kind == .rent && index >= at && index <= (event?.last ?? count)
                    if !vacancy && !replacesRent { result[index].rent += flow.rent }
                    result[index].other += flow.other
                    result[index].costs += flow.costs
                }
            }
            for event in events {
                let at = event.start(goal: goal)
                guard result.indices.contains(at) else { continue }
                switch event.value.kind {
                case .sale:
                    result[at].release += event.amount
                    result[at].propertyRemoved += event.holding
                    result[at].debtRemoved += event.securedDebt
                    result[at].conversionEffect += event.amount - event.holding + event.securedDebt
                    result[at].events.append("Venda · " + event.title)
                case .rent, .pension:
                    let last = min(event.last ?? count - 1, count - 1)
                    if at <= last {
                        for index in at...last {
                            if event.value.kind == .pension { result[index].pension += event.amount }
                            else if scenario.stress != .vacancy || !(goal..<min(goal + 6, count)).contains(index) {
                                result[index].rent += max(0, event.amount)
                            }
                        }
                        result[at].events.append((event.value.kind == .rent ? "Aluguel · " : "Renda da previdência · ") + event.title)
                        if result.indices.contains(last + 1) { result[last + 1].events.append("Fim do fluxo · " + event.title) }
                    }
                case .redemption: break
                }
                if event.value.housingCost > 0 && (event.value.kind == .sale || event.value.kind == .rent) {
                    let last = event.value.kind == .sale ? count - 1 : min(event.last ?? count - 1, count - 1)
                    if at <= last {
                        for index in at...last { result[index].costs += FinancialFormat.double(event.value.housingCost) }
                    }
                }
            }
            for fund in genericFunds {
                let event = eventsByAsset[fund.asset.id]
                let releaseIndex = event?.start(goal: goal) ?? fund.release
                guard let index = releaseIndex, result.indices.contains(index) else { continue }
                let fullMonths = index == 0 ? 0 : Double(index - 1) + firstFraction
                let carrying = fund.value * pow(1 + rate, fullMonths)
                let proceeds = event == nil ? carrying : event?.value.kind == .redemption ? event?.amount ?? 0 : 0
                result[index].lockedRemoved += carrying
                result[index].release += proceeds
                result[index].conversionEffect += proceeds - carrying
                if event?.value.kind != .pension {
                    result[index].events.append((event == nil ? "Vencimento · " : "Resgate · ") + fund.asset.name)
                }
            }
            for index in 1..<count {
                if result[index].rent > 0, result[index - 1].rent == 0 {
                    result[index].events.append("Início ou retomada de aluguel")
                } else if result[index].rent == 0, result[index - 1].rent > 0 {
                    result[index].events.append("Fim ou interrupção de aluguel")
                }
            }
            return result
        }

        let initialConfirmed = JourneyEngine.netContributions(p, from: start, to: now)
        let monthlyIncrease = FinancialFormat.double(scenario.monthlyExtra)
        let goalIncome = FinancialFormat.double(plan.monthlyGoal)
        let schedules = members.map { (offset($0.goal), offset($0.end), $0.contribution, $0.support) }
        func run(_ inputs: [Month], target: Int, extra: Double = 0, collect: Bool = false,
                 startingAt: Int = 0, replacement: Double? = nil) -> Run {
            var result = Run()
            var available = replacement ?? initialAvailable
            var locked = initialLocked
            var scheduledBalance = initialScheduledBalance
            var earmarked = 0.0
            var property = initialProperty
            var debt = totalDebt
            let delay = target - officialIndex
            let starts = schedules.map { $0.0 <= 0 ? 0 : max(0, $0.0 + delay) }
            let begin = starts.min() ?? target
            for index in startingAt..<count {
                if Task.isCancelled { return Run(covered: false) }
                let month = inputs[index]
                let fraction = index == 0 ? firstFraction : 1
                let payment = payments[index]
                let opening = available + debtReserve + locked + scheduledBalance + earmarked + outside + property - debt
                let startingScheduled = scheduledBalance
                scheduledBalance = max(0, scheduledBalance + payment.growth - payment.removal)
                earmarked += payment.earmarked
                if replacement == nil || index != startingAt { available += month.release }
                locked = max(0, locked - month.lockedRemoved)
                property -= month.propertyRemoved
                debt -= month.debtRemoved
                let beforeGrowth = available
                let beforeLocked = locked
                let growthFactor = pow(1 + rate, fraction)
                let financialGrowth = beforeGrowth * (growthFactor - 1)
                let cashFactor = scenario.stress == .lowerDistributions && (target..<target + 12).contains(index) ? 0.7 : 1
                let financialIncome = max(0, beforeGrowth * incomeRate * fraction * cashFactor)
                locked *= growthFactor
                var contribution = 0.0
                var support = 0.0
                for (position, item) in schedules.enumerated() where index < starts[position] && index < item.1 {
                    contribution += item.2
                    support += item.3
                }
                if index == 0 { contribution = max(0, contribution - FinancialFormat.double(initialConfirmed)) }
                if index < target { contribution += monthlyIncrease + extra }
                if index < begin { support = 0 }
                let goalSpending = index >= begin ? goalIncome * fraction : 0
                let income = (month.rent + month.pension + month.other) * fraction + payment.cash
                let costs = month.costs * fraction
                let supportUsed = min(support * fraction, max(0, goalSpending + costs - income))
                let need = max(0, goalSpending + costs - income - supportUsed)
                let netResources = max(0, beforeGrowth + financialGrowth + contribution)
                let covered = min(need, plan.withdrawals ? netResources : min(netResources, financialIncome))
                let uncovered = need - covered
                if uncovered > 0.01 {
                    result.covered = false
                    if !collect { return result }
                }
                let retainedIncome = max(0, income - goalSpending - costs)
                available = netResources - covered + retainedIncome
                if collect {
                    var labels = month.events + payment.events
                    if index == target { labels.insert("Data da meta", at: 0) }
                    result.rows.append(.init(date: index == 0 ? now : dates[index],
                                             openingWealth: opening, available: beforeGrowth, locked: beforeLocked + startingScheduled,
                                             outside: outside + debtReserve + earmarked - payment.earmarked, property: property, debt: debt,
                                             closingAvailable: available, closingLocked: locked + scheduledBalance,
                                             closingWealth: available + debtReserve + locked + scheduledBalance + earmarked + outside + property - debt,
                                             contributions: contribution, growth: financialGrowth + locked - beforeLocked + payment.growth,
                                             rent: month.rent * fraction, pension: month.pension * fraction,
                                             otherIncome: month.other * fraction, costs: costs,
                                             financialIncome: financialIncome,
                                             recurringIncome: max(0, month.rent + month.pension + month.other + beforeGrowth * incomeRate * cashFactor - month.costs + payment.cash - payment.principal),
                                             support: supportUsed,
                                             principal: max(0, covered - financialIncome), spending: goalSpending,
                                             uncovered: uncovered, conversions: month.release,
                                             conversionEffect: month.conversionEffect + payment.cash + payment.earmarked - payment.removal,
                                             events: labels,
                                             scheduledCash: scheduled.isEmpty ? nil : payment.cash,
                                             scheduledPrincipal: scheduled.isEmpty ? nil : payment.principal))
                }
            }
            return result
        }

        func minimum(_ succeeds: (Double) -> Bool) -> Double? {
            if succeeds(0) { return 0 }
            var high = 1.0
            while high < 1e12 && !Task.isCancelled && !succeeds(high) { high *= 2 }
            guard high < 1e12, !Task.isCancelled else { return nil }
            var low = 0.0
            for _ in 0..<48 {
                guard !Task.isCancelled else { return nil }
                let middle = (high + low) / 2
                if succeeds(middle) { high = middle } else { low = middle }
            }
            return (high * 100).rounded(.up) / 100
        }
        let inputs = timeline(for: goal)
        let projection = run(inputs, target: goal, collect: true)
        guard !Task.isCancelled, projection.rows.count == count, projection.rows.allSatisfy({ $0.closingWealth.isFinite && abs($0.closingWealth) < 1e60 }) else { return nil }
        let requirement = minimum {
            run(inputs, target: goal, startingAt: goal, replacement: $0).covered
        }
        let extra = projection.covered ? 0 : goal > 0 ? minimum { run(inputs, target: goal, extra: $0).covered } : nil
        var viable: Date?
        if estimateDate, invalid.isEmpty {
            let movesWithGoal = scenario.stress == .vacancy || events.contains { $0.value.atGoal }
            for candidate in 0..<count {
                if Task.isCancelled { return nil }
                if events.contains(where: { event in
                    guard event.value.atGoal else { return false }
                    if let last = event.last, last < candidate { return true }
                    guard event.value.kind == .redemption, let maturity = byAsset[event.value.assetID]?.availability else { return false }
                    return (candidate == 0 ? now : dates[candidate]) < maturity
                }) { continue }
                if run(!movesWithGoal || candidate == goal ? inputs : timeline(for: candidate), target: candidate).covered {
                    viable = candidate == 0 ? now : dates[candidate]
                    break
                }
            }
        }
        let planned = members.enumerated().reduce(Decimal.zero) { total, pair in
            let goalMonth = schedules[pair.offset].0
            let shifted = goalMonth <= 0 ? 0 : max(0, goalMonth + goal - officialIndex)
            return total + (shifted > 0 ? Decimal(pair.element.contribution) : 0)
        } + (goal > 0 ? scenario.monthlyExtra : 0)
        return StrategicPlanReport(referenceDate: now, goalDate: goal == 0 ? now : dates[goal], incomeGoal: plan.monthlyGoal,
                                   periods: projection.rows, assets: assetRows, issues: issues,
                                   invalidEvents: invalid, requiredAtGoal: requirement, additionalMonthly: extra,
                                   firstViableDate: viable, plannedMonthly: planned, confirmedThisMonth: initialConfirmed,
                                   remainingThisMonth: max(0, planned - initialConfirmed))
    }

    private static func member(birth: Date?, goal: Int, end: Int, contribution: Decimal,
                               support: Decimal, now: Date) -> Member? {
        let calendar = JourneyEngine.calendar
        guard let birth, birth <= now, (1..<end).contains(goal), end <= 120, contribution >= 0, support >= 0,
              let target = calendar.date(byAdding: .year, value: goal, to: birth),
              let final = calendar.date(byAdding: .year, value: end, to: birth) else { return nil }
        return Member(goal: JourneyEngine.monthStart(target), end: JourneyEngine.monthStart(final),
                      contribution: FinancialFormat.double(contribution), support: FinancialFormat.double(support))
    }
}

public enum PlanRealComparison {
    /// A frozen projection is expressed in the purchasing power of its reference month.
    public static func inflationFactor(reference: Date, observed: Date, points: [IndicatorPoint]) -> Decimal? {
        let first = JourneyEngine.monthStart(reference)
        let last = JourneyEngine.monthStart(observed)
        guard first <= last else { return nil }
        if first == last { return 1 }
        let byMonth = Dictionary(grouping: points) { JourneyEngine.monthStart($0.date) }
        var month = first
        var factor: Decimal = 1
        while month < last {
            guard let next = JourneyEngine.calendar.date(byAdding: .month, value: 1, to: month),
                  let matches = byMonth[next], matches.count == 1,
                  let index = matches.first?.value, !index.isNaN, index > -100 else { return nil }
            factor *= 1 + index / 100
            month = next
        }
        return factor > 0 && !factor.isNaN ? factor : nil
    }
}
