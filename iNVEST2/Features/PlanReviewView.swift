import SwiftUI
import InvestCore

struct PlanReviewView: View {
    @Environment(InvestStore.self) private var store
    let report: StrategicPlanReport
    @State private var state = PlanLocalState()
    @State private var month: Date
    @State private var wealth = ""
    @State private var contributions = ""
    @State private var income = ""
    @State private var wealthNegative = false
    @State private var contributionsNegative = false
    @State private var incomeNegative = false
    @State private var checked = false
    @State private var ready = false
    @State private var error: String?
    @State private var inflation: Inflation?

    private let calendar = JourneyEngine.calendar

    private struct Inflation {
        var month: Date
        var reference: Date
        var factor: Decimal?
    }

    init(report: StrategicPlanReport) {
        self.report = report
        let start = JourneyEngine.monthStart(Date())
        _month = State(initialValue: JourneyEngine.calendar.date(byAdding: .month, value: -1, to: start) ?? start)
    }

    var body: some View {
        let file = store.planLocalFile
        let household = StrategicPlanEngine.householdKey(store.planningPortfolio)
        let reference = state.references[household]
        let review = state.reviews.first { $0.household == household && $0.month == month }
        let expected = reference?.periods.first { $0.date == month }
        Form {
            Section {
                DatePicker("Mês de fechamento", selection: $month, in: ...lastClosedMonthEnd, displayedComponents: .date)
                    .accessibilityHint("Qualquer dia seleciona o mês inteiro")
                    .environment(\.calendar, calendar).environment(\.timeZone, calendar.timeZone)
                Text("A revisão é salva neste aparelho. Escolha um mês encerrado e confirme os saldos e fluxos desse mês.")
                    .font(.footnote)
            } header: { Text("Fechamento mensal") }

            if file == nil {
                Section { Text("Reconecte a conta da família para acessar as revisões deste aparelho.") }
            } else if !ready && error == nil {
                Section { ProgressView("Abrindo revisões…") }
            } else if ready && store.hideValues {
                Section { Label("Valores ocultos. Exiba os valores para revisar o fechamento.", systemImage: "lock") }
            } else if ready {
                Section("O que você conferiu") {
                    MoneyField("Patrimônio líquido no fim do mês", text: $wealth)
                    Toggle("Dívidas superaram ativos e caixa", isOn: $wealthNegative)
                    MoneyField("Aportes menos retiradas no mês", text: $contributions)
                    Toggle("Retiradas superaram aportes", isOn: $contributionsNegative)
                    MoneyField("Renda passiva recebida menos custos pagos", text: $income)
                    Toggle("Custos superaram recebimentos", isOn: $incomeNegative)
                    Text("Use o patrimônio completo, com bens, caixa e dívidas. No modo Família, informe o patrimônio familiar e os fluxos dos participantes do plano. Informe zero se não houve movimento.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                    Toggle("Conferi os valores de " + planMonthTitle(month), isOn: $checked)
                    Button(review == nil ? "Confirmar fechamento" : "Atualizar fechamento") {
                        save(file, household: household)
                    }.disabled(!checked || numbers == nil)
                        .accessibilityIdentifier("plan-review-confirm")
                }
            }
            if let review {
                Section("Real x previsto") {
                    Text("Fechamento confirmado em " + review.confirmedAt.formatted(date: .numeric, time: .omitted))
                        .font(.footnote)
                    if let expected, let reference {
                        if let adjusted = inflation, adjusted.month == month, adjusted.reference == reference.date,
                           let factor = adjusted.factor {
                            Text("Valores em reais de " + planMonthTitle(reference.date) + " · IPCA do Banco Central (SGS 433)")
                                .font(.footnote).foregroundStyle(Theme.muted)
                            comparison("Patrimônio líquido", actual: review.wealth / factor, forecast: expected.wealth)
                            comparison("Aportes líquidos", actual: review.contributions / factor, forecast: expected.contributions)
                            comparison("Renda passiva líquida", actual: review.income / factor, forecast: expected.income)
                        } else {
                            Text("A comparação precisa de todos os meses de IPCA publicados para mostrar valores na mesma base.")
                                .font(.footnote)
                            PlanAmountRow(title: "Patrimônio líquido informado", value: review.wealth, hidden: store.hideValues)
                            PlanAmountRow(title: "Aportes líquidos informados", value: review.contributions, hidden: store.hideValues)
                            PlanAmountRow(title: "Renda passiva líquida informada", value: review.income, hidden: store.hideValues)
                        }
                    } else {
                        Text("Seu fechamento está registrado. A comparação aparece nos meses cobertos pela referência congelada.")
                            .font(.footnote)
                        PlanAmountRow(title: "Patrimônio líquido informado", value: review.wealth, hidden: store.hideValues)
                        PlanAmountRow(title: "Aportes líquidos informados", value: review.contributions, hidden: store.hideValues)
                        PlanAmountRow(title: "Renda passiva líquida informada", value: review.income, hidden: store.hideValues)
                    }
                }
            }
            if let reference {
                Section {
                    Text("Referência congelada em " + reference.date.formatted(date: .numeric, time: .omitted) + ". Novos registros e importações não deslocam essa referência.")
                        .font(.footnote)
                }
            } else {
                Section {
                    Text("Seu primeiro fechamento com uma projeção completa guarda a referência para os próximos meses.")
                        .font(.footnote)
                }
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(Theme.amber) }
            }
        }.navigationTitle("Revisar o mês").navigationBarTitleDisplayMode(.inline)
            .task(id: file) { load(file, household: household) }
            .onChange(of: household) { _, _ in populate(household) }
            .onChange(of: month) { _, date in
                let normalized = JourneyEngine.monthStart(date)
                if normalized != date { month = normalized }
                populate(household)
            }
            .task(id: InflationInput(month: month, reference: review == nil || expected == nil ? nil : reference?.date)) {
                guard let reference, review != nil, expected != nil else { inflation = nil; return }
                let requested = month
                let referenceMonth = JourneyEngine.monthStart(reference.date)
                let from = calendar.date(byAdding: .month, value: 1, to: referenceMonth) ?? referenceMonth
                let to = calendar.date(byAdding: .month, value: 1, to: requested) ?? requested
                let cached = store.indicators.first { $0.indicator == .ipcaMonthly }?.points ?? []
                if let factor = PlanRealComparison.inflationFactor(reference: reference.date, observed: requested, points: cached) {
                    inflation = Inflation(month: requested, reference: reference.date, factor: factor)
                    return
                }
                let disableNetwork = ProcessInfo.processInfo.arguments.contains("--disable-market-network")
                let points = disableNetwork ? [] : (try? await MarketClient().benchmark(series: 433, from: from, to: to)) ?? []
                guard !Task.isCancelled else { return }
                inflation = Inflation(month: requested, reference: reference.date,
                                      factor: PlanRealComparison.inflationFactor(reference: reference.date, observed: requested, points: points))
            }
    }

    private struct InflationInput: Equatable {
        var month: Date
        var reference: Date?
    }

    private var lastClosedMonthEnd: Date {
        JourneyEngine.monthStart(Date()).addingTimeInterval(-1)
    }

    private var numbers: (Decimal, Decimal, Decimal)? {
        guard let wealth = FinancialFormat.parse(wealth), let contributions = FinancialFormat.parse(contributions),
              let income = FinancialFormat.parse(income) else { return nil }
        return (wealthNegative ? -abs(wealth) : abs(wealth),
                contributionsNegative ? -abs(contributions) : abs(contributions),
                incomeNegative ? -abs(income) : abs(income))
    }

    private func comparison(_ title: String, actual: Decimal, forecast: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.headline)
            PlanAmountRow(title: "Confirmado", value: actual, hidden: store.hideValues)
            PlanAmountRow(title: "Previsto na referência", value: forecast, hidden: store.hideValues)
            PlanAmountRow(title: "Diferença", value: actual - forecast, hidden: store.hideValues)
        }.padding(.vertical, 3)
    }

    private func load(_ file: URL?, household: String) {
        ready = false; state = .init(); error = nil
        guard let file else { return }
        do {
            state = try PlanLocalState.load(from: file)
            ready = true
            populate(household)
        } catch {
            self.error = "Não foi possível abrir as revisões deste aparelho."
        }
    }

    private func populate(_ household: String) {
        let saved = state.reviews.first { $0.household == household && $0.month == month }
        wealth = saved.map { FinancialFormat.editable(abs($0.wealth)) } ?? ""
        contributions = saved.map { FinancialFormat.editable(abs($0.contributions)) } ?? ""
        income = saved.map { FinancialFormat.editable(abs($0.income)) } ?? ""
        wealthNegative = (saved?.wealth ?? 0) < 0
        contributionsNegative = (saved?.contributions ?? 0) < 0
        incomeNegative = (saved?.income ?? 0) < 0
        checked = false
    }

    private func save(_ file: URL?, household: String) {
        guard let file, file == store.planLocalFile, checked, month <= lastClosedMonthEnd,
              let (wealth, contributions, income) = numbers else { return }
        do {
            state = try PlanLocalState.update(file) {
                $0.reviews.removeAll { $0.household == household && $0.month == month }
                $0.reviews.append(.init(month: month, household: household, wealth: wealth,
                                        contributions: contributions, income: income))
                if $0.references[household] == nil, report.issues.isEmpty {
                    $0.references[household] = PlanFrozenReference(report)
                }
            }
            checked = false
            error = nil
        } catch {
            self.error = "Não foi possível guardar o fechamento neste aparelho."
        }
    }
}
