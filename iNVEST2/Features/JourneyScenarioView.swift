import SwiftUI
import InvestCore

struct JourneyScenarioView:View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft=Portfolio()
    @State private var result:StrategicPlanReport?
    @State private var adopted=false
    @State private var baseFingerprint=""
    @State private var calculation:Task<Void,Never>?
    @State private var revision=0
    var body:some View {
        Form {
            Section("Experimente sem alterar seu plano") {
                Text("Compare renda, prazo e aportes em reais de hoje. Somente ‘Adotar cenário’ salva as alterações.").font(.caption)
                MoneyField("Renda mensal desejada",value:Binding(get:{draft.wealthState.plan?.monthlyGoal ?? 0},set:{draft.wealthState.plan?.monthlyGoal=$0;calculate()}))
            }
            if let family=draft.family {
                ForEach(family.people.filter{!$0.inactive && $0.participatesInPlan}) {person in
                    Section(person.name) {
                        MoneyField("Aporte mensal",value:personValue(person.id))
                        Stepper("Renda aos \(person.targetAge) anos",value:personAge(person.id),in:18...100)
                    }
                }
            } else {
                Section("Seu ritmo") {
                    MoneyField("Aporte mensal",value:Binding(get:{draft.wealthState.plan?.monthlyContribution ?? 0},set:{draft.wealthState.plan?.monthlyContribution=$0;calculate()}))
                    Stepper("Renda aos \(draft.wealthState.plan?.targetAge ?? 60) anos",value:Binding(get:{draft.wealthState.plan?.targetAge ?? 60},set:{draft.wealthState.plan?.targetAge=$0;calculate()}),in:18...100)
                }
            }
            Section("Resultado do cenário") {
                if let result {
                    if let required = result.requiredAtGoal {
                        PlanAmountRow(title: "Capital necessário na data", value: Decimal(required), hidden: store.hideValues)
                    }
                    if let row = result.goalPeriod {
                        PlanAmountRow(title: "Capital disponível na data", value: Decimal(row.available), hidden: store.hideValues)
                    }
                    if let extra = result.additionalMonthly, extra > 0 {
                        PlanAmountRow(title: "Aporte adicional por mês", value: Decimal(extra), hidden: store.hideValues)
                    }
                    if !result.issues.isEmpty { Text("Projeção parcial · há dados a conferir").font(.footnote).foregroundStyle(Theme.amber) }
                    Text(result.firstViableDate.map { "Primeira data viável estimada: " + planMonthTitle($0) } ?? "Meta sem cobertura no horizonte projetado.")
                    Text("Data desejada: " + planMonthTitle(result.goalDate))
                    Button("Adotar cenário") {
                        guard JourneyProjectionEngine.fingerprint(store.canonicalPortfolio)==baseFingerprint else {store.errorMessage="O plano foi alterado enquanto você simulava. Abra uma nova comparação para usar os dados atuais.";return}
                        adopted=store.update {p in
                            p.wealthState.plan?.monthlyGoal=draft.wealthState.plan?.monthlyGoal ?? 0
                            if p.family==nil {p.wealthState.plan?.monthlyContribution=draft.wealthState.plan?.monthlyContribution ?? 0;p.wealthState.plan?.targetAge=draft.wealthState.plan?.targetAge ?? 60}
                            else {for i in p.family!.people.indices {if let value=draft.family?.people.first(where:{$0.id==p.family!.people[i].id}) {p.family!.people[i].monthlyContribution=value.monthlyContribution;p.family!.people[i].targetAge=value.targetAge}}}
                        }
                        if adopted {dismiss()}
                    }.disabled(adopted)
                } else {Text("Configure e confirme o plano, e revise datas e valores para calcular.")}
            }
        }.navigationTitle("Comparar cenários")
        .onAppear {draft=store.canonicalPortfolio;baseFingerprint=JourneyProjectionEngine.fingerprint(draft);calculate()}.onDisappear {calculation?.cancel()}
    }
    private func personValue(_ id:String)->Binding<Decimal> {Binding(get:{draft.family?.people.first{$0.id==id}?.monthlyContribution ?? 0},set:{v in if let i=draft.family?.people.firstIndex(where:{$0.id==id}) {draft.family?.people[i].monthlyContribution=v;calculate()}})}
    private func personAge(_ id:String)->Binding<Int> {Binding(get:{draft.family?.people.first{$0.id==id}?.targetAge ?? 60},set:{v in if let i=draft.family?.people.firstIndex(where:{$0.id==id}) {draft.family?.people[i].targetAge=v;calculate()}})}
    private func calculate() {
        result=nil
        revision += 1;let current=revision,p=draft;calculation?.cancel()
        calculation = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let report = await buildStrategicPlan(p, now: Date(), retirement: store.retirement.settings)
            guard !Task.isCancelled, current == revision else { return }
            result = report
        }
    }
}
