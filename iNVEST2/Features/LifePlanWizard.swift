import SwiftUI
import InvestCore

struct LifePlanEditorView:View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var plan=LifePlan()
    @State private var step=0
    @State private var loaded=false
    @State private var calculator=false
    private let titles=["Renda desejada","Prazo e aportes","Como simular","Revisão"]
    private var result:JourneyProjection? {var p=store.planningPortfolio;p.wealthState.plan=plan;return JourneyProjectionEngine.project(p,estimateDate:false)}
    private var validPlan:Bool {var p=store.planningPortfolio;p.positions=[];p.wealthState.plan=plan;return JourneyProjectionEngine.project(p,estimateDate:false) != nil}
    private var canContinue:Bool {
        switch step {
        case 0:plan.monthlyGoal>0
        case 1:store.canonicalPortfolio.family != nil || (plan.birthDate<=Date() && plan.targetAge<plan.finalAge && plan.monthlyContribution>=0)
        case 2:validPlan
        default:true
        }
    }
    var body:some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:8) {
                Text("Etapa \(step+1) de \(titles.count) · \(titles[step])").font(.subheadline.bold())
                ProgressView(value:Double(step+1),total:Double(titles.count)).tint(Theme.blue)
            }.padding().background(Theme.background)
            Form {
                if step==0 {
                    Section(store.canonicalPortfolio.family==nil ? "Quanto você quer receber por mês?":"Quanto a família quer receber por mês?") {
                        MoneyField("Renda mensal em reais de hoje",value:$plan.monthlyGoal)
                        Text("Informe o valor total necessário para o padrão de vida desejado, incluindo as despesas de todos que dependem dessa renda.").font(.subheadline)
                        Button {calculator=true} label:{Label("Calcular renda desejada",systemImage:"list.clipboard")}.frame(minHeight:44).accessibilityIdentifier("calculate-desired-income")
                        Text("Não sabe quanto precisa? Um passo a passo ajuda com moradia, carro e transporte, saúde, viagens e escola dos dependentes. Você confere a soma antes de usá-la.").font(.caption)
                    }
                    if !plan.budget.isEmpty || !plan.dependents.isEmpty {
                        Section("Seu cálculo auxiliar") {
                            Text("\(plan.dependents.count) dependentes · \(plan.budget.filter{$0.monthlyCost>0}.count) despesas gerais")
                            Text("Estimativa do orçamento: \(FinancialFormat.money(IncomeBudgetEngine.total(budget:plan.budget,dependents:plan.dependents))) por mês")
                            Text("Estes valores só ajudam a escolher a renda desejada. Não são somados novamente na projeção.").font(.caption)
                        }
                    }
                }
                if step==1 {
                    if let family=store.canonicalPortfolio.family {
                        Section("Quando cada pessoa quer viver de renda?") {
                            ForEach(family.people.filter{!$0.inactive}) {person in NavigationLink(person.name) {FamilyPersonEditor(person:person)}}
                            Text("A meta de renda é única para a família. Cada participante informa sua data de nascimento, prazo e aporte. Confira esses dados no perfil de cada pessoa.").font(.caption)
                        }
                    } else {
                        Section("Seu prazo") {
                            DatePicker("Nascimento",selection:$plan.birthDate,in:...Date(),displayedComponents:.date)
                            Stepper("Começar aos \(plan.targetAge) anos",value:$plan.targetAge,in:18...100)
                            Stepper("Planejar até \(plan.finalAge) anos",value:$plan.finalAge,in:19...120)
                            MoneyField("Aporte mensal livre após despesas",value:$plan.monthlyContribution)
                            Text("O aporte é dinheiro novo disponível para investir. As despesas do orçamento já devem estar pagas.").font(.caption)
                        }
                    }
                    Section("Você quer manter o patrimônio?") {
                        Toggle("Permitir usar parte do capital",isOn:$plan.withdrawals)
                        Text(plan.withdrawals ? "A simulação permite consumir o capital ao longo do período, até a idade final informada.":"A simulação busca pagar sua renda preservando o poder de compra do capital.").font(.caption)
                    }
                }
                if step==2 {
                    if let family=store.canonicalPortfolio.family {
                        let pending=family.people.filter{!$0.inactive && $0.participatesInPlan && ($0.birthDate==nil || $0.birthDate!>Date() || $0.targetAge >= $0.finalAge)}
                        if !pending.isEmpty {Section("Faltam dados dos participantes") {
                            ForEach(pending) {person in NavigationLink("Completar perfil de \(person.name)") {FamilyPersonEditor(person:person)}}
                            Text("Estes dados definem o prazo. As taxas abaixo só poderão ser confirmadas depois dessa conferência.").font(.caption)
                        }}
                    }
                    PlanAssumptionsEditor(plan:$plan)
                    if !validPlan {
                        Text("Para continuar, confirme as hipóteses e confira o prazo. Na família, os participantes do plano precisam ter nascimento, idade desejada e aporte preenchidos. Se você deseja preservar o capital, a taxa de renda não pode superar a de crescimento.").font(.caption).foregroundStyle(Theme.amber)
                    }
                }
                if step==3 {
                    Section("A direção do seu patrimônio") {
                        Text(FinancialFormat.money(plan.monthlyGoal)+" por mês").font(.title2.bold())
                        Text("Meta total, em poder de compra de hoje. Despesas e dependentes já foram considerados ao escolher esse valor.").font(.caption)
                        Text("Crescimento real: \(plan.realReturn.formatted())% ao ano · renda real: \(plan.realIncomeRate.formatted())% ao ano").font(.subheadline)
                    }
                    if let result {
                        Section("Seu caminho calculado") {
                            metric("Capital financeiro hoje",result.capitalNow)
                            metric("Capital necessário na data escolhida",result.requiredAtGoal)
                            metric("Projetado na data escolhida",result.projectedAtGoal)
                            metric("Aporte mensal adicional",result.additionalMonthly)
                            JourneyChart(report:result,baseline:nil,throughGoal:true)
                            Text("O valor dos imóveis continua no patrimônio. Somente sua renda recorrente participa do plano; o imóvel não é vendido pela simulação. As distribuições financeiras não são contadas duas vezes.").font(.caption)
                        }
                    }
                    Section {
                        Button("Guardar meu plano") {if store.update({$0.wealthState.plan=plan}) {dismiss()}}.buttonStyle(.borderedProminent).disabled(!validPlan)
                    }
                }
            }.id(step)
            HStack {
                if step>0 {Button("Voltar") {step-=1}.frame(minWidth:70,minHeight:44)}
                Spacer()
                if step<3 {Button("Continuar") {step+=1}.buttonStyle(.borderedProminent).frame(minHeight:44).disabled(!canContinue)}
            }.padding().background(Theme.background)
        }.navigationTitle("Configurar meu plano").navigationBarTitleDisplayMode(.inline)
            .onAppear {if !loaded {plan=store.planningPortfolio.wealthState.plan ?? LifePlan();loaded=true}}
            .sheet(isPresented:$calculator) {IncomeBudgetWizard(plan:plan) {budget,dependents,total in plan.budget=budget;plan.dependents=dependents;plan.monthlyGoal=total}}
    }
    private func metric(_ title:String,_ value:Double)->some View {VStack(alignment:.leading,spacing:4) {Text(title).font(.caption);Text(FinancialFormat.money(Decimal(value))).font(.title3.bold()).moneyPrivacy(store.hideValues)}}
}
private struct PlanAssumptionsEditor:View {
    @Binding var plan:LifePlan
    private var example:Decimal {let value=100000*(pow(1+plan.realIncomeRate/100,1/12.0)-1);return value.isFinite ? Decimal(value):0}
    var body:some View {
        Section {
            Text("Como o patrimônio pode sustentar a renda?").font(.headline)
            Text("Para desenhar o futuro precisamos escolher hipóteses. Comece por um cenário ilustrativo e veja o significado de cada número. Não são cotações nem promessas de retorno.").font(.subheadline)
        }
        Section("Escolha um ponto de partida") {
            scenario("Mais cauteloso",growth:2,income:2)
            scenario("Intermediário",growth:4,income:3)
            scenario("Mais favorável",growth:6,income:4)
        }
        Section("1 · Crescimento do patrimônio") {
            Text("\(plan.realReturn.formatted())% ao ano acima da inflação").font(.headline)
            Text("É o retorno total médio da carteira, incluindo rendimentos reinvestidos, já descontando inflação, taxas e impostos. O dinheiro cresce no modelo durante a construção do patrimônio.").font(.caption)
        }
        Section("2 · Parte disponível como renda") {
            Text("\(plan.realIncomeRate.formatted())% ao ano em poder de compra de hoje").font(.headline)
            Text("É a parte que você pretende usar como renda sem comprometer o objetivo escolhido. No modelo, R$ 100 mil poderiam sustentar aproximadamente \(FinancialFormat.money(example)) por mês com esta taxa.").font(.caption)
            Text("Esta taxa é uma hipótese para o futuro. A renda observada dos seus bens fica separada, na página principal.").font(.caption)
        }
        Section {
            DisclosureGroup("Quero personalizar as taxas") {
                Stepper("Crescimento real: \(plan.realReturn.formatted())% a.a.",value:$plan.realReturn,in:0...20,step:0.25)
                Stepper("Taxa de renda: \(plan.realIncomeRate.formatted())% a.a.",value:$plan.realIncomeRate,in:0.25...20,step:0.25)
            }
            Text("Todos os valores são mostrados em reais de hoje. Você não precisa preencher outra taxa de inflação para esta projeção.").font(.caption)
            Toggle("Entendi e confirmei estas hipóteses",isOn:$plan.confirmed)
        }
        .onChange(of:plan.realReturn) {_,_ in plan.confirmed=false}
        .onChange(of:plan.realIncomeRate) {_,_ in plan.confirmed=false}
    }
    private func scenario(_ title:String,growth:Double,income:Double)->some View {
        Button {plan.realReturn=growth;plan.realIncomeRate=income;plan.confirmed=false} label:{
            HStack(alignment:.top,spacing:12) {
                Image(systemName:plan.realReturn==growth && plan.realIncomeRate==income ? "checkmark.circle.fill":"circle").foregroundStyle(Theme.blue)
                VStack(alignment:.leading,spacing:4) {Text(title).font(.headline);Text("Crescimento \(growth.formatted())% · renda \(income.formatted())% ao ano").font(.caption).foregroundStyle(Theme.muted)}
            }.frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
