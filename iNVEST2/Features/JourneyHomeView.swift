import SwiftUI
import Charts
import InvestCore

struct JourneyHomeView:View {
    @Environment(InvestStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var period=0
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
                incomeCard(d)
                productiveCard(d)
                if let report=d.projection {
                    Card {
                        SectionHeading(title:"Seu plano de renda",caption:store.canonicalPortfolio.family==nil ? "O caminho até sua meta":"Uma meta para toda a família")
                        Text("Meta: \(FinancialFormat.money(report.incomeGoal)) / mês").font(.headline).moneyPrivacy(store.hideValues)
                        Text("\(FinancialFormat.number(Decimal(report.progress*100)))% do capital construído").font(.subheadline).moneyPrivacy(store.hideValues).accessibilityIdentifier("goal-progress")
                        ProgressView(value:min(1,report.progress)).tint(Theme.blue).moneyPrivacy(store.hideValues)
                        Text("Capital necessário na data: \(FinancialFormat.money(Decimal(report.requiredAtGoal)))").font(.subheadline).moneyPrivacy(store.hideValues).accessibilityIdentifier("goal-required")
                        Text("Faltam \(FinancialFormat.money(Decimal(report.gapNow))) · data escolhida: \(report.desiredDate.formatted(date:.abbreviated,time:.omitted))").font(.caption).moneyPrivacy(store.hideValues)
                        Button("Ver meu plano e próximos passos") {router.tab = .lifePlan}.buttonStyle(ActionSurfaceStyle())
                    }
                } else {
                    Card {
                        let hasPlan=store.canonicalPortfolio.wealthState.plan != nil
                        SectionHeading(title:hasPlan ? "Seu plano está salvo":"Qual renda você quer construir?",caption:hasPlan ? "Complete a revisão para calcular o caminho":"Descubra a renda necessária para seu padrão de vida")
                        Button(hasPlan ? "Concluir revisão do plano":"Definir minha renda futura") {router.open(.planEditor,in:.lifePlan)}.buttonStyle(ActionSurfaceStyle())
                    }
                }
                Card {
                    SectionHeading(title:"Próximos passos",caption:store.canonicalPortfolio.family==nil ? "Seu caminho até a renda futura":"Compromissos do plano familiar")
                    Picker("Horizonte",selection:$period) {Text("Este mês").tag(0);Text("Este ano").tag(1);Text("Próximos anos").tag(2)}.pickerStyle(.segmented)
                    if period==0 {
                        Text("Aportes confirmados: \(FinancialFormat.money(d.monthContribution)) de \(FinancialFormat.money(d.monthTarget))").font(.subheadline).moneyPrivacy(store.hideValues)
                        ForEach(Array(d.actions.prefix(3))) {action in
                            VStack(alignment:.leading,spacing:6) {Text(action.title).font(.subheadline.bold()).moneyPrivacy(store.hideValues);Text(action.detail).font(.caption).foregroundStyle(Theme.muted).moneyPrivacy(store.hideValues);Button(action.button) {router.action(action.destination)}.buttonStyle(ActionSurfaceStyle())}
                        }
                        if d.actions.isEmpty {Text("Nenhuma pendência identificada com os dados disponíveis.").font(.subheadline)}
                    } else if period==1 {
                        Text("Aportes do ano: \(FinancialFormat.money(d.yearContribution)) / \(FinancialFormat.money(d.yearTarget))").font(.headline).moneyPrivacy(store.hideValues)
                        if let point=d.projection?.monthlyPoints.first(where:{JourneyEngine.calendar.component(.year,from:$0.date)>JourneyEngine.calendar.component(.year,from:d.now)}) {Text("Capital esperado na virada do ano: \(FinancialFormat.money(Decimal(point.capital)))").moneyPrivacy(store.hideValues)}
                        Button("Revisar aportes e retiradas") {router.open(.contributions,in:.lifePlan)}.buttonStyle(ActionSurfaceStyle())
                    } else {
                        if let report=d.projection {ForEach(Array(report.points.filter{$0.date>d.now && $0.date<=report.desiredDate}.prefix(3))) {point in
                            JourneyMilestone(point:point)
                        }} else {Text("Configure o plano para ver os marcos anuais.")}
                        Button("Ver todos os marcos") {router.tab = .lifePlan}.buttonStyle(ActionSurfaceStyle())
                    }
                }
                if let report=d.projection {
                    Card {SectionHeading(title:"Evolução do plano",caption:"Capital financeiro · reais de hoje");JourneyChart(report:report,baseline:d.baseline,throughGoal:true);Button("Abrir meu plano") {router.tab = .lifePlan}.buttonStyle(ActionSurfaceStyle())}
                }
                HStack {Button {router.open(.market)} label:{Label("Mercado",systemImage:"globe")}.buttonStyle(.bordered);Spacer();Button {router.tab = .radar} label:{Label("Radar",systemImage:"dot.radiowaves.left.and.right")}.buttonStyle(.bordered)}
            } else {ProgressView("Organizando seu patrimônio…").frame(maxWidth:.infinity)}
        }.navigationTitle("Início").navigationBarTitleDisplayMode(.inline)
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

struct JourneyGoalSummary:View {
    @Environment(InvestStore.self) private var store
    let report:JourneyProjection
    var compact=false
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Divider().overlay(.white.opacity(0.2))
            Text("\(store.canonicalPortfolio.family==nil ? "Meta":"Meta da família"): \(FinancialFormat.money(report.incomeGoal))/mês").font(.headline).moneyPrivacy(store.hideValues)
            Text("\(FinancialFormat.number(Decimal(report.progress*100)))% construído · \(report.desiredDate.formatted(.dateTime.month(.abbreviated).year()))").font(.caption).moneyPrivacy(store.hideValues).accessibilityIdentifier("goal-progress")
            ProgressView(value:min(1,report.progress)).tint(Theme.cyan).moneyPrivacy(store.hideValues)
            Text("Capital necessário na data: \(FinancialFormat.money(Decimal(report.requiredAtGoal)))").font(.subheadline).moneyPrivacy(store.hideValues).accessibilityIdentifier("goal-required")
            Text("Capital financeiro hoje: \(FinancialFormat.money(Decimal(report.capitalNow))) · faltam \(FinancialFormat.money(Decimal(report.gapNow)))").font(.caption).moneyPrivacy(store.hideValues)
            if report.capitalPartial {Text("Cenário parcial: há dados de patrimônio ou caixa pendentes.").font(.caption)}
        }
    }
}
struct JourneyChart:View {
    @Environment(InvestStore.self) private var store
    let report:JourneyProjection
    let baseline:PlanBaseline?
    var throughGoal=false
    private var limit:Date {throughGoal ? report.desiredDate:report.monthlyPoints.last?.date ?? report.desiredDate}
    var body:some View {
        Chart {
            ForEach(report.points.filter{$0.date<=limit}) {p in LineMark(x:.value("Data",p.date),y:.value("Capital",max(0,p.capital)),series:.value("Série","Cenário atual")).foregroundStyle(by:.value("Série","Cenário atual"))}
            ForEach(baseline?.points.filter{$0.date<=limit} ?? []) {p in LineMark(x:.value("Data",p.date),y:.value("Capital",max(0,p.capital)),series:.value("Série","Plano salvo")).foregroundStyle(by:.value("Série","Plano salvo")).lineStyle(StrokeStyle(lineWidth:2,dash:[5,4]))}
            RuleMark(x:.value("Meta",report.desiredDate)).foregroundStyle(Theme.muted.opacity(0.5))
        }.chartForegroundStyleScale(["Cenário atual":Theme.blue,"Plano salvo":Color.gray]).chartYAxis {AxisMarks {value in AxisGridLine();AxisValueLabel {if let number=value.as(Double.self) {Text(number,format:.number.notation(.compactName)).font(.caption2)}}}}.frame(height:180).moneyPrivacy(store.hideValues)
    }
}
struct JourneyMilestone:View {
    @Environment(InvestStore.self) private var store
    let point:JourneyPoint
    var body:some View {VStack(alignment:.leading,spacing:4) {Text(point.date.formatted(.dateTime.month(.abbreviated).year())).font(.subheadline.bold());Text("Capital: \(FinancialFormat.money(Decimal(point.capital))) · capacidade de renda: \(FinancialFormat.money(Decimal(max(0,point.incomeCapacity))))/mês").font(.caption).moneyPrivacy(store.hideValues)}}
}
