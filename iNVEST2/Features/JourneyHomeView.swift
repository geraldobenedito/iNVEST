import SwiftUI
import InvestCore

struct JourneyHomeView:View {
    @Environment(InvestStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var period=0
    @State private var selectedProjectionDate: Date?
    var body:some View {
        Screen {
            if let d=store.journey {
                VStack(alignment:.leading,spacing:14) {
                    HStack {Label(store.netWorthTitle,systemImage:"chart.pie").font(.subheadline.weight(.medium));Spacer();Button {store.hideValues.toggle()} label:{Image(systemName:store.hideValues ? "eye.slash":"eye")}.buttonStyle(CompactIconButtonStyle()).accessibilityLabel("Ocultar ou mostrar valores").accessibilityIdentifier("home-privacy-button")}
                    Text(FinancialFormat.money(d.wealth.knownNet)).font(.system(.largeTitle,design:.rounded).bold()).moneyPrivacy(store.hideValues).accessibilityIdentifier("home-net-worth")
                    Text("\(d.wealth.isPartial ? "Total parcial · " : "")Ativos + caixa confirmado − dívidas").font(.caption).foregroundStyle(.white.opacity(0.85))
                    Text(valuationDates(d)).font(.caption2).foregroundStyle(.white.opacity(0.8))
                    ViewThatFits(in:.horizontal) {
                        HStack {wealthPart("Ativos e caixa",d.wealth.knownGross);Spacer();wealthPart("Dívidas",d.wealth.debt)}
                        VStack(alignment:.leading,spacing:8) {wealthPart("Ativos e caixa",d.wealth.knownGross);wealthPart("Dívidas",d.wealth.debt)}
                    }
                }.padding(20).foregroundStyle(.white).background(Theme.hero,in:RoundedRectangle(cornerRadius:26))
                if store.canonicalPortfolio.family != nil {Text("Patrimônio e renda: \(store.selectedPersonName ?? "família"). Plano e próximos passos: família.").font(.caption).foregroundStyle(Theme.muted)}
                if let name=store.selectedPersonName,d.wealth.assets.isEmpty {
                    Card {
                        Label("Visão individual de \(name)",systemImage:"person.crop.circle").font(.headline)
                        Text("Ainda não há patrimônio atribuído a esta pessoa. Isso não apaga os dados da família. Importe seus investimentos ou confira a titularidade dos registros.").font(.subheadline).foregroundStyle(Theme.muted)
                        Button("Ver patrimônio da família") {store.familyScope = .family}.buttonStyle(ActionSurfaceStyle())
                    }
                }
                if d.wealth.assets.isEmpty && store.selectedPersonName == nil {
                    Card {
                        SectionHeading(title: "Comece seu patrimônio", caption: "Traga seus investimentos ou planeje o primeiro aporte.")
                        Button("Já tenho investimentos") { router.showImport = true }.buttonStyle(ActionSurfaceStyle())
                        Button("Quero construir patrimônio") { router.open(.retirementReserve, in: .lifePlan) }
                            .buttonStyle(ActionSurfaceStyle())
                    }
                }
                Card {
                    SectionHeading(title: "Dinheiro que entra", caption: "Recebido e próximos pagamentos")
                    if d.income.monthComplete || d.income.month != 0 || d.income.costs != 0 {
                        PlanAmountRow(title: "Renda líquida recebida no mês", value: d.income.month - d.income.costs,
                                      hidden: store.hideValues)
                    } else {
                        Text("Recebimentos do mês a conferir").font(.caption)
                    }
                    if let estimate = store.financialCalendar?.next90Days {
                        PlanAmountRow(title: "Líquido previsto em 90 dias", value: estimate, hidden: store.hideValues)
                    }
                    NavigationLink(value: JourneyRoute.incomeCalendar) {
                        Label("Ver calendário de renda", systemImage: "calendar")
                    }.buttonStyle(ActionSurfaceStyle())
                }
                planCard
                incomeCard(d)
                productiveCard(d)
                Card {
                    SectionHeading(title:"Próximos passos",caption:store.canonicalPortfolio.family==nil ? "Seu caminho até a renda futura":"Compromissos do plano familiar")
                    Picker("Horizonte",selection:$period) {Text("Este mês").tag(0);Text("Este ano").tag(1);Text("Próximos anos").tag(2)}.pickerStyle(.segmented)
                    if period==0 {
                        Text("Aportes confirmados: \(FinancialFormat.money(d.monthContribution)) de \(FinancialFormat.money(d.monthTarget))").font(.subheadline).moneyPrivacy(store.hideValues)
                        ForEach(Array(d.actions.prefix(3))) {action in
                            VStack(alignment:.leading,spacing:6) {Text(action.title).font(.subheadline.bold()).moneyPrivacy(store.hideValues);Text(action.detail).font(.caption).foregroundStyle(Theme.muted).moneyPrivacy(store.hideValues);Button(action.button) {router.action(action.destination)}.buttonStyle(ActionSurfaceStyle())}
                        }
                        if d.actions.isEmpty && store.strategicPlan?.firstShortfall == nil {
                            Text("Nenhuma pendência identificada com os dados disponíveis.").font(.subheadline)
                        }
                        if let first = store.strategicPlan?.firstShortfall {
                            Text("Na projeção, parte da renda fica sem cobertura a partir de " + planMonthTitle(first) + ".")
                                .font(.subheadline)
                            Button("Ver opções para o plano") { router.tab = .lifePlan }.buttonStyle(ActionSurfaceStyle())
                        }
                    } else if period==1 {
                        Text("Aportes do ano: \(FinancialFormat.money(d.yearContribution)) / \(FinancialFormat.money(d.yearTarget))").font(.headline).moneyPrivacy(store.hideValues)
                        let year = JourneyEngine.calendar.component(.year, from: d.now)
                        if let point = store.strategicPlan?.periods.last(where: { JourneyEngine.calendar.component(.year, from: $0.date) == year }) {
                            PlanAmountRow(title: "Capital disponível no fim do ano", value: Decimal(point.closingAvailable), hidden: store.hideValues)
                        }
                        Button("Revisar aportes e retiradas") {router.open(.contributions,in:.lifePlan)}.buttonStyle(ActionSurfaceStyle())
                    } else {
                        if let report = store.strategicPlan {
                            let years = report.periods.filter { $0.date > report.referenceDate && JourneyEngine.calendar.component(.month, from: $0.date) == 12 }
                            ForEach(Array(years.prefix(3))) { point in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(planMonthTitle(point.date)).font(.subheadline.bold())
                                    PlanAmountRow(title: "Capital disponível", value: Decimal(point.closingAvailable), hidden: store.hideValues)
                                    PlanAmountRow(title: "Renda recorrente por mês", value: Decimal(point.recurringIncome), hidden: store.hideValues)
                                }
                            }
                        } else { Text("Configure o plano para ver os marcos anuais.") }
                        Button("Ver todos os marcos") { router.tab = .lifePlan }.buttonStyle(ActionSurfaceStyle())
                    }
                }
                if let report = store.strategicPlan {
                    Card {
                        SectionHeading(title: "Evolução do plano", caption: "Capital disponível · reais de hoje")
                        if store.hideValues {
                            Label("Gráfico oculto", systemImage: "lock").font(.subheadline).foregroundStyle(Theme.muted)
                        } else {
                            StrategicPlanChart(report: report, metric: .available,
                                               selection: selectedProjectionDate.flatMap { report.period(in: $0) },
                                               pickedDate: $selectedProjectionDate)
                        }
                        Button("Abrir meu plano") { router.tab = .lifePlan }.buttonStyle(ActionSurfaceStyle())
                    }
                }
                HStack {Button {router.open(.market)} label:{Label("Mercado",systemImage:"globe")}.buttonStyle(.bordered);Spacer();Button {router.tab = .radar} label:{Label("Radar",systemImage:"dot.radiowaves.left.and.right")}.buttonStyle(.bordered)}
            } else {ProgressView("Organizando seu patrimônio…").frame(maxWidth:.infinity)}
        }.navigationTitle("Início").navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder private var planCard: some View {
        if let report = store.strategicPlan {
            Card {
                SectionHeading(title: "Seu plano de renda", caption: planMonthTitle(report.goalDate))
                PlanAmountRow(title: "Meta por mês", value: report.incomeGoal, hidden: store.hideValues)
                if let goal = report.goalPeriod {
                    let cash = goal.recurringIncome + (goal.scheduledPrincipal ?? 0) + goal.support
                    PlanAmountRow(title: "Cobertura mensal projetada na meta",
                                  value: min(report.incomeGoal, Decimal(max(0, cash))), hidden: store.hideValues)
                }
                Label(!report.issues.isEmpty ? "Dados a conferir" : report.isOnTrack ? "No caminho" : "Precisa de ajuste",
                      systemImage: report.isOnTrack ? "checkmark.circle" : "exclamationmark.circle")
                    .font(.subheadline.weight(.semibold)).accessibilityIdentifier("goal-progress")
                if let required = report.requiredAtGoal {
                    PlanAmountRow(title: "Capital necessário na data", value: Decimal(required),
                                  hidden: store.hideValues, identifier: "goal-required")
                }
                if let gap = report.gapAtGoal, gap > 0 {
                    PlanAmountRow(title: "Quanto faltaria na data", value: Decimal(gap), hidden: store.hideValues)
                }
                Button("Ver meu plano e próximos passos") { router.tab = .lifePlan }.buttonStyle(ActionSurfaceStyle())
            }
        } else if store.isCalculatingStrategicPlan {
            Card { ProgressView("Calculando seu plano…") }
        } else {
            Card {
                let hasPlan = store.planningPortfolio.wealthState.plan != nil
                SectionHeading(title: hasPlan ? "Seu plano está salvo" : "Qual renda você quer construir?",
                               caption: hasPlan ? "Complete a revisão para calcular o caminho" : "Descubra a renda necessária para seu padrão de vida")
                Button(hasPlan ? "Concluir revisão do plano" : "Definir minha renda futura") {
                    router.open(.planEditor, in: .lifePlan)
                }.buttonStyle(ActionSurfaceStyle())
            }
        }
    }

    private func valuationDates(_ d:JourneyDashboard)->String {
        let dates=d.wealth.assets.compactMap(\.asOf)
        guard let first=dates.min(),let last=dates.max() else{return "Sem data de avaliação confirmada"}
        return "Avaliações: \(first.formatted(date:.numeric,time:.omitted)) a \(last.formatted(date:.numeric,time:.omitted))"
    }
    private func wealthPart(_ title:String,_ amount:Decimal)->some View {VStack(alignment:.leading,spacing:4) {Text(title).font(.caption).foregroundStyle(.white.opacity(0.8));Text(FinancialFormat.money(amount)).font(.subheadline.bold()).moneyPrivacy(store.hideValues)}}
    private func incomeCard(_ d:JourneyDashboard)->some View {
        let income=d.passive
        return Card {
            HStack {SectionHeading(title:store.isFamilyOverview ? "Renda recorrente da família":"Sua renda recorrente",caption:"Proventos dos papéis + aluguéis informados");Spacer();Button {router.open(.incomeAssets,in:.portfolio)} label:{Image(systemName:"arrow.up.right")}.buttonStyle(CompactIconButtonStyle()).accessibilityLabel("Ver bens que geram renda").accessibilityIdentifier("home-income-assets-button")}
            Text(income.hasKnownIncome ? FinancialFormat.money(income.monthlyGross)+" / mês":"Renda a conferir").font(.system(.title,design:.rounded).bold()).moneyPrivacy(store.hideValues).accessibilityIdentifier("home-recurring-income")
            Text(income.isPartial ? "Estimativa parcial · confira histórico e classificação":"Estimativa mensal · antes dos custos cadastrados").font(.caption).foregroundStyle(Theme.muted)
            incomeLine("Proventos dos papéis · média mensal",income.paperMonthly)
            incomeLine("Aluguéis mensais",income.rentMonthly)
            if income.otherMonthly != 0 {incomeLine("Outras rendas recorrentes",income.otherMonthly)}
            Divider()
            ViewThatFits(in:.horizontal) {
                HStack(alignment:.top) {yieldMetric("Por mês",income.monthlyRate);Spacer();yieldMetric("Ao ano equivalente",income.annualRate)}
                VStack(alignment:.leading,spacing:12) {yieldMetric("Por mês",income.monthlyRate);yieldMetric("Ao ano equivalente",income.annualRate)}
            }
            Text("Renda estimada somente dos itens geradores ÷ \(FinancialFormat.money(income.productiveValue)) em bens que geram renda. Não usa todo o patrimônio nem representa valorização.").font(.caption).foregroundStyle(Theme.muted).moneyPrivacy(store.hideValues)
            if income.monthlyCosts>0 {
                incomeLine("Custos recorrentes cadastrados",income.monthlyCosts)
                incomeLine("Após esses custos",income.monthlyNet)
            }
            DisclosureGroup("Como esta renda é calculada") {
                Text("Papéis: recebimentos de \(income.annualStart.formatted(date:.numeric,time:.omitted)) a \(income.annualEnd.formatted(date:.numeric,time:.omitted)), divididos por 12; ou renda periódica informada. Aluguéis: contrato ou lançamento recorrente, sem contar os dois. Não cria recebimentos no extrato.").font(.caption).foregroundStyle(Theme.muted)
                Text("Recebido neste mês: \(FinancialFormat.money(d.income.month)) · 12 meses completos: \(FinancialFormat.money(d.income.trailing12))").font(.caption).foregroundStyle(Theme.muted).moneyPrivacy(store.hideValues)
            }.font(.subheadline).frame(minHeight:44)
            Button("Ver extrato de recebimentos") {router.tab = .income}.buttonStyle(ActionSurfaceStyle()).accessibilityLabel("Abrir recebimentos")
        }
    }
    private func yieldMetric(_ title:String,_ amount:Decimal?)->some View {VStack(alignment:.leading,spacing:4) {Text(title).font(.caption).foregroundStyle(Theme.muted);Text(amount.map{FinancialFormat.number($0)+"%"} ?? "A conferir").font(.title3.bold()).moneyPrivacy(store.hideValues)}}
    private func incomeLine(_ title:String,_ amount:Decimal)->some View {HStack(alignment:.top) {Text(title).foregroundStyle(Theme.muted);Spacer();Text(FinancialFormat.money(amount)).fontWeight(.semibold).multilineTextAlignment(.trailing)}.font(.subheadline).moneyPrivacy(store.hideValues)}
    private func productiveCard(_ d:JourneyDashboard)->some View {
        Card {
            SectionHeading(title:"Seu patrimônio, por função",caption:"O que gera renda agora e o que constrói valor para depois")
            assetShortcut("Geram renda",value:d.passive.productiveValue,percent:d.wealth.percent(.distributes),symbol:"banknote",route:.incomeAssets)
            assetShortcut("Demais bens",value:d.wealth.knownGross-d.passive.productiveValue,percent:d.wealth.knownGross>0 ? (d.wealth.knownGross-d.passive.productiveValue)/d.wealth.knownGross*100:nil,symbol:"square.stack.3d.up",route:.otherAssets)
            if store.canonicalPortfolio.family != nil {
                Divider()
                assetShortcut("Bens adquiridos em conjunto",value:d.passive.jointValue,percent:nil,symbol:"person.2",route:.jointAssets)
                assetShortcut("Bens individuais",value:d.passive.individualValue,percent:nil,symbol:"person",route:.individualAssets)
            }
            Text("Percentuais sobre ativos e caixa avaliados, antes das dívidas. Itens ainda sem classificação ficam em Demais bens para conferência.").font(.caption2).foregroundStyle(Theme.muted)
        }
    }
    private func assetShortcut(_ title:String,value:Decimal,percent:Decimal?,symbol:String,route:JourneyRoute)->some View {
        Button {router.open(route,in:.portfolio)} label:{HStack(spacing:12) {
            Image(systemName:symbol).foregroundStyle(Theme.blue).frame(width:30)
            VStack(alignment:.leading,spacing:4) {Text(title).font(.subheadline.bold()).foregroundStyle(Theme.ink);Text(FinancialFormat.money(value)+(percent.map{" · \(FinancialFormat.number($0))%"} ?? "")).font(.caption).foregroundStyle(Theme.muted).moneyPrivacy(store.hideValues)}
            Spacer();Image(systemName:"chevron.right").font(.caption).foregroundStyle(Theme.muted)
        }.frame(minHeight:54).padding(.horizontal,12).padding(.vertical,6).background(Theme.ice.opacity(0.45),in:RoundedRectangle(cornerRadius:14)).overlay {RoundedRectangle(cornerRadius:14).strokeBorder(Theme.border)}.contentShape(Rectangle())}.buttonStyle(.plain)
    }
}
