import SwiftUI
import InvestCore

/// A draft calculator: only the explicit final action changes the desired monthly income.
struct IncomeBudgetWizard:View {
    @Environment(\.dismiss) private var dismiss
    @State private var budget:[BudgetItem]
    @State private var children:[Dependent]
    @State private var step=0
    let apply:([BudgetItem],[Dependent],Decimal)->Void
    init(plan:LifePlan,apply:@escaping([BudgetItem],[Dependent],Decimal)->Void) {
        _budget=State(initialValue:IncomeBudgetEngine.preparedBudget(plan.budget))
        _children=State(initialValue:plan.dependents.map(IncomeBudgetEngine.preparedChild));self.apply=apply
    }
    private let titles=["Sua casa","Seu dia a dia","Saúde e proteção","Dependentes","Viagens e qualidade de vida","Sua renda desejada"]
    private var total:Decimal {IncomeBudgetEngine.total(budget:budget,dependents:children)}
    private var valid:Bool {budget.allSatisfy{$0.monthlyCost>=0} && children.allSatisfy{IncomeBudgetEngine.dependentMonthly($0)>=0 && ($0.budget ?? []).allSatisfy{$0.monthlyCost>=0}}}
    var body:some View {
        NavigationStack {
            VStack(spacing:0) {
                VStack(alignment:.leading,spacing:8) {
                    Text("Etapa \(step+1) de \(titles.count) · \(titles[step])").font(.subheadline.bold())
                    ProgressView(value:Double(step+1),total:Double(titles.count)).tint(Theme.blue)
                }.padding()
                Form {
                    if step<3 || step==4 {
                        let index=step==4 ? 3:step
                        Section {
                            Text(question(index)).font(.headline)
                            Text("Pense no padrão de vida que deseja manter. Informe reais de hoje; valores anuais serão divididos por 12. Evite repetir os custos dos dependentes que serão detalhados na próxima etapa.").font(.caption)
                        }
                        budgetSection(index)
                    }
                    if step==3 {
                        Section {
                            Text("Quem depende da renda da família?").font(.headline)
                            Text("Detalhe escola, saúde e cuidados de cada pessoa. Alimentação ou transporte já informados nas despesas gerais não precisam ser repetidos aqui. Esses custos só ajudam a calcular sua meta total; não serão somados novamente na projeção.").font(.caption)
                        }
                        ForEach($children) {$child in
                            Section(child.name.isEmpty ? "Dependente":child.name) {
                                TextField("Nome ou apelido",text:$child.name)
                                Toggle("Informar nascimento",isOn:Binding(get:{child.birthDateConfirmed != false},set:{child.birthDateConfirmed=$0}))
                                if child.birthDateConfirmed != false {DatePicker("Nascimento do dependente",selection:$child.birthDate,in:...Date(),displayedComponents:.date)}
                                if child.budget != nil {
                                    ForEach(Binding(get:{child.budget ?? []},set:{child.budget=$0})) {$item in BudgetAmountRow(item:$item)}
                                }
                                Button("Remover dependente",role:.destructive) {children.removeAll{$0.id==child.id}}
                            }
                        }
                        Button("Adicionar dependente") {var child=Dependent();child.birthDateConfirmed=false;children.append(IncomeBudgetEngine.preparedChild(child))}
                    }
                    if step==5 {
                        Section("Estimativa mensal para seu padrão de vida") {
                            Text(FinancialFormat.money(total)).font(.largeTitle.bold()).accessibilityIdentifier("income-budget-total")
                            ForEach(IncomeBudgetEngine.categories.indices,id:\.self) {index in
                                let names=IncomeBudgetEngine.categories[index].items
                                summary(IncomeBudgetEngine.categories[index].title,budget.filter{names.contains($0.name)}.map(\.monthlyCost).reduce(0,+))
                            }
                            summary("Dependentes",children.map{IncomeBudgetEngine.dependentMonthly($0)}.reduce(0,+))
                            let known=Set(IncomeBudgetEngine.categories.flatMap(\.items))
                            if budget.contains(where:{!known.contains($0.name) && $0.monthlyCost != 0}) {summary("Outras despesas já informadas",budget.filter{!known.contains($0.name)}.map(\.monthlyCost).reduce(0,+))}
                            Text("Este é o valor total da renda desejada. As despesas e os dependentes não criam lançamentos nem aumentam novamente a necessidade da projeção.").font(.caption)
                            Button("Usar esta renda desejada") {
                                var saved=children
                                for i in saved.indices {saved[i].monthlyCost=IncomeBudgetEngine.dependentMonthly(saved[i])}
                                apply(budget,saved,total);dismiss()
                            }.buttonStyle(.borderedProminent).disabled(!valid || total<=0)
                        }
                    }
                }.id(step)
                HStack {
                    if step>0 {Button("Voltar") {step-=1}.frame(minWidth:70,minHeight:44)}
                    Spacer()
                    if step<5 {Button("Continuar") {step+=1}.accessibilityIdentifier("income-budget-next").buttonStyle(.borderedProminent).frame(minHeight:44).disabled(!valid)}
                }.padding().background(Theme.background)
            }.navigationTitle("Calcular renda desejada").navigationBarTitleDisplayMode(.inline)
                .toolbar {ToolbarItem(placement:.cancellationAction) {Button("Cancelar") {dismiss()}}}
        }
    }
    private func question(_ index:Int)->String {switch index {case 0:"Quanto custa morar como vocês desejam?";case 1:"Como será a alimentação e o deslocamento?";case 2:"Quanto precisam reservar para a saúde?";default:"Quanto querem reservar para aproveitar a vida?"}}
    @ViewBuilder private func budgetSection(_ index:Int)->some View {
        Section(IncomeBudgetEngine.categories[index].title) {
            ForEach(budget.indices.filter{IncomeBudgetEngine.categories[index].items.contains(budget[$0].name)},id:\.self) {i in BudgetAmountRow(item:$budget[i])}
        }
        if index==3 {
            let known=Set(IncomeBudgetEngine.categories.flatMap(\.items))
            Section("Outras despesas já cadastradas") {
                ForEach(budget.indices.filter{!known.contains(budget[$0].name)},id:\.self) {i in BudgetAmountRow(item:$budget[i])}
            }
        }
    }
    private func summary(_ title:String,_ amount:Decimal)->some View {HStack {Text(title);Spacer();Text(FinancialFormat.money(amount)).monospacedDigit()}.font(.subheadline)}
}
private struct BudgetAmountRow:View {
    @Binding var item:BudgetItem
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Text(item.name).font(.subheadline.bold())
            Picker("Frequência · \(item.name)",selection:Binding(get:{item.annualAmount != nil},set:{annual in item.annualAmount=annual ? item.monthlyCost*12:nil})) {
                Text("Por mês").tag(false);Text("Por ano").tag(true)
            }.pickerStyle(.segmented).accessibilityIdentifier("budget-frequency-"+item.name)
            MoneyField(item.name,value:Binding(get:{item.annualAmount ?? item.monthlyCost},set:{amount in
                if item.annualAmount != nil {item.annualAmount=amount;item.monthlyCost=amount/12}else{item.monthlyCost=amount}
            }),showTitle:false)
            if item.annualAmount != nil {Text("Equivale a \(FinancialFormat.money(item.monthlyCost)) por mês.").font(.caption).foregroundStyle(Theme.muted)}
        }.padding(.vertical,4)
    }
}
