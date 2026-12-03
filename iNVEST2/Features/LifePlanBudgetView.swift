import SwiftUI
import InvestCore

struct PlanBudgetView: View {
    let plan: LifePlan
    let date: Date
    let hidden: Bool

    var body: some View {
        let detail = plan.budget.filter { $0.monthlyCost != 0 }
        let dependents = plan.dependents.map { ($0, IncomeBudgetEngine.dependentMonthly($0, at: date)) }.filter { $0.1 != 0 }
        let total = IncomeBudgetEngine.total(budget: plan.budget, dependents: plan.dependents, at: date)
        Card {
            SectionHeading(title: "Renda desejada", caption: "Valor mensal em reais de hoje")
            Text(FinancialFormat.money(plan.monthlyGoal) + " / mês")
                .font(.title.bold()).monospacedDigit().moneyPrivacy(hidden)
        }
        Card {
            SectionHeading(title: "Como a meta foi montada", caption: nil)
            if !detail.isEmpty || !dependents.isEmpty {
                PlanAmountRow(title: "Total mensal do orçamento", value: total, hidden: hidden)
                if plan.monthlyGoal != total {
                    PlanAmountRow(title: plan.monthlyGoal > total ? "Meta acima do orçamento em" : "Meta abaixo do orçamento em",
                                  value: abs(plan.monthlyGoal - total), hidden: hidden)
                }
                ForEach(IncomeBudgetEngine.categories, id: \.title) { category in
                    expenseGroup(category.title, items: detail.filter { category.items.contains($0.name) })
                }
                let known = Set(IncomeBudgetEngine.categories.flatMap(\.items))
                expenseGroup("Outras despesas", items: detail.filter { !known.contains($0.name) })
                if !dependents.isEmpty {
                    PlanBudgetGroup(title: "Dependentes", total: dependents.reduce(0) { $0 + $1.1 }, hidden: hidden) {
                        ForEach(dependents, id: \.0.id) { dependent, amount in
                            PlanAmountRow(title: dependent.name.isEmpty ? "Dependente" : dependent.name, value: amount, hidden: hidden)
                            ForEach((dependent.budget ?? []).filter { $0.monthlyCost != 0 }) { item in
                                expense(item).padding(.leading, 12)
                            }
                        }
                    }
                }
                Text("O orçamento serve de referência para definir a meta. A projeção usa o valor escolhido como renda desejada.")
                    .font(.caption).foregroundStyle(Theme.muted)
            } else {
                Text("Seu plano tem uma meta definida. Para detalhar as despesas, abra Configurar meu plano e toque em Calcular renda desejada.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private func expenseGroup(_ title: String, items: [BudgetItem]) -> some View {
        if !items.isEmpty {
            PlanBudgetGroup(title: title, total: items.map(\.monthlyCost).reduce(0, +), hidden: hidden) {
                ForEach(items) { expense($0) }
            }
        }
    }

    private func expense(_ item: BudgetItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            PlanAmountRow(title: item.name, value: item.monthlyCost, hidden: hidden)
            if let annual = item.annualAmount {
                Text(FinancialFormat.money(annual) + " por ano, dividido por 12")
                    .font(.caption).foregroundStyle(Theme.muted).moneyPrivacy(hidden)
            }
        }
    }
}

private struct PlanBudgetGroup<Content: View>: View {
    let title: String
    let total: Decimal
    let hidden: Bool
    @ViewBuilder var content: Content
    @State private var expanded = false

    var body: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                    Text(FinancialFormat.money(total) + " / mês").font(.caption).moneyPrivacy(hidden)
                }
                Spacer(minLength: 4)
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.bold())
            }
        }.buttonStyle(ActionSurfaceStyle())
            .accessibilityValue(expanded ? "Expandido" : "Recolhido")
            .accessibilityIdentifier("plan-budget-group-" + title)
        if expanded {
            VStack(alignment: .leading, spacing: 12) { content }.padding(.horizontal, 12)
        }
    }
}
