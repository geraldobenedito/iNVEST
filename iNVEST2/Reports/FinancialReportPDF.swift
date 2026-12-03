import InvestCore
import UIKit

@MainActor
enum FinancialReportPDF {
    static func make(_ report: FinancialReportSnapshot) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "iNVEST - Relatório de patrimônio e renda",
            kCGPDFContextCreator as String: "iNVEST"
        ]
        return UIGraphicsPDFRenderer(bounds: Page.bounds, format: format).pdfData { context in
            let page = Page(context, report: report)
            overview(report, on: page)
            investments(report, on: page)
            properties(report, on: page)
            income(report, on: page)
            if !report.individualFamilyScope { plan(report, on: page) }
            if let scenario = report.simulatedIncome { simulation(scenario, on: page) }
        }
    }

    private static func overview(_ report: FinancialReportSnapshot, on page: Page) {
        let wealth = report.dashboard.wealth
        let investments = wealth.assets.filter { $0.isFinancial && !$0.isCash }
        let properties = wealth.assets.filter { !$0.isFinancial }
        let cash = wealth.assets.filter(\.isCash)
        let hasValuation = wealth.assets.contains { $0.value != nil } || wealth.debt > 0
        page.begin("Visão patrimonial")
        page.hero("Patrimônio líquido conhecido", hasValuation || !wealth.isPartial ? money(wealth.knownNet) : "A conferir")
        page.row("Investimentos", amount: money(knownValue(investments)))
        page.row("Imóveis e lotes", amount: money(knownValue(properties)))
        page.row("Caixa confirmado", amount: money(cash.isEmpty ? nil : knownValue(cash)))
        page.row("Patrimônio bruto conhecido", amount: hasValuation ? money(wealth.knownGross) : "A conferir")
        page.row("Dívidas cadastradas", amount: money(wealth.debt))

        let dates = wealth.assets.filter { $0.value != nil }.compactMap(\.asOf)
        if let first = dates.min(), let last = dates.max() {
            let range = date(first) == date(last) ? date(first) : "\(date(first)) a \(date(last))"
            page.note("Datas das avaliações e confirmações de caixa: \(range).")
        }
        if wealth.isPartial {
            page.note("Total parcial. Há posições sem avaliação ou caixa sem confirmação.")
        }

        page.heading("Composição do patrimônio bruto conhecido")
        for (label, assets) in [("Investimentos", investments), ("Imóveis e lotes", properties), ("Caixa confirmado", cash)] {
            guard let amount = knownValue(assets), amount > 0, wealth.knownGross > 0 else { continue }
            page.bar(label, share: amount / wealth.knownGross, amount: money(amount))
        }
        page.note("Patrimônio líquido = ativos e caixa confirmado menos dívidas. Os percentuais usam os valores brutos conhecidos.")
        let actions = report.dashboard.actions.filter {
            !report.individualFamilyScope || ($0.destination != .contribution && $0.destination != .plan && $0.destination != .configurePlan)
        }
        if !actions.isEmpty {
            page.heading("Pontos para conferir")
            for action in actions.prefix(3) { page.note(action.title + ". " + action.detail) }
        }
    }

    private static func investments(_ report: FinancialReportSnapshot, on page: Page) {
        page.begin("Carteira financeira")
        let groups = report.composition.groups.filter { $0.kind != .properties }.sorted {
            if $0.knownValue == $1.knownValue { return $0.kind.title < $1.kind.title }
            return $0.knownValue > $1.knownValue
        }
        let total = groups.map(\.knownValue).reduce(0, +)
        page.heading("Alocação por tipo")
        if groups.isEmpty { page.note("Nenhum investimento registrado nesta visão.") }
        for group in groups {
            if total > 0, group.hasKnownValue {
                page.bar(group.kind.title, share: group.knownValue / total, amount: money(group.knownValue))
            } else {
                page.row(group.kind.title, amount: money(group.hasKnownValue ? group.knownValue : nil))
            }
        }
        let missing = groups.map(\.unvaluedCount).reduce(0, +)
        page.note("Participação sobre os investimentos avaliados, sem imóveis físicos ou caixa."
                  + (missing > 0 ? " \(missing) posição(ões) sem avaliação." : ""))
        let valued: [(position: Position, value: Decimal)] = report.portfolio.positions.compactMap { position in
            position.currentValue.map { (position, $0) }
        }
        let positions = valued.sorted { lhs, rhs in
            if lhs.value == rhs.value { return lhs.position.id < rhs.position.id }
            return lhs.value > rhs.value
        }
        if !positions.isEmpty {
            page.heading("Maiores posições avaliadas")
            for (position, value) in positions.prefix(8) {
                page.row(position.name.isEmpty ? position.symbol : position.name, amount: money(value))
            }
        }
    }

    private static func properties(_ report: FinancialReportSnapshot, on page: Page) {
        let properties = report.portfolio.wealthState.properties
        let liabilities = report.portfolio.wealthState.liabilities
        guard !properties.isEmpty || !liabilities.isEmpty else { return }
        let linked = Dictionary(grouping: liabilities.compactMap { debt in
            debt.propertyID.map { ($0, debt) }
        }, by: { $0.0 })
        page.begin("Imóveis e dívidas")
        for property in properties {
            let debts = linked[property.id, default: []]
            let balance = debts.map { $0.1.balance }.reduce(0, +)
            page.reserve(165, continuation: "Imóveis e dívidas")
            page.heading(property.name.isEmpty ? property.kind : property.name)
            var details = property.purpose + " · Avaliação de " + date(property.asOf)
            if let oldestDebt = debts.map({ $0.1.asOf }).min(), let latestDebt = debts.map({ $0.1.asOf }).max() {
                let range = date(oldestDebt) == date(latestDebt) ? date(oldestDebt) : "\(date(oldestDebt)) a \(date(latestDebt))"
                details += " · Saldos devedores de " + range
            }
            page.note(details)
            page.row("Valor na visão selecionada", amount: money(property.ownedValue))
            page.row("Saldo devedor vinculado cadastrado", amount: money(balance))
            page.row("Capital líquido conhecido", amount: money(property.ownedValue - balance))
            if property.isRented(on: report.now), property.rentalAmount > 0 {
                page.row("Aluguel contratual bruto por mês", amount: money(property.rentalAmount * property.ownership / 100))
            }
        }
        let propertyIDs = Set(properties.map(\.id))
        let other = liabilities.filter { $0.propertyID.map { !propertyIDs.contains($0) } ?? true }
        if !other.isEmpty {
            page.reserve(54, continuation: "Imóveis e dívidas")
            page.heading("Demais dívidas cadastradas")
            for debt in other {
                page.reserve(48, continuation: "Imóveis e dívidas")
                page.row(debt.name.isEmpty ? "Dívida" : debt.name, amount: money(debt.balance))
                page.note("Saldo informado em " + date(debt.asOf))
            }
        }
    }

    private static func income(_ report: FinancialReportSnapshot, on page: Page) {
        let dashboard = report.dashboard
        let passive = dashboard.passive
        page.begin("Renda passiva")
        let thisMonth = report.incomeHistory.last?.net ?? (dashboard.income.monthComplete ? 0 : nil)
        page.hero("Renda líquida registrada no mês corrente", money(thisMonth))
        page.note("Recebimentos passivos menos custos pagos. \(dashboard.income.monthComplete ? "Cobertura confirmada." : "Cobertura parcial ou a conferir.")")
        page.heading("Estimativa mensal recorrente")
        page.row("Proventos médios dos papéis", amount: money(passive.hasKnownIncome ? passive.paperMonthly : nil))
        page.row("Aluguéis estimados", amount: money(passive.hasKnownIncome ? passive.rentMonthly : nil))
        page.row("Outras rendas recorrentes", amount: money(passive.hasKnownIncome ? passive.otherMonthly : nil))
        page.row("Renda recorrente bruta estimada", amount: money(passive.hasKnownIncome ? passive.monthlyGross : nil))
        page.row("Patrimônio gerador de renda", amount: money(dashboard.wealth.assets.isEmpty ? nil : passive.productiveValue))
        page.row("Renda sobre a base geradora", amount: passive.monthlyRate.map { percent($0) + " ao mês" } ?? "A conferir")
        page.note("Estimativas antes dos custos. Histórico de proventos de \(date(passive.annualStart)) a \(date(passive.annualEnd)). \(passive.isPartial ? "Estimativa parcial." : "")")
        page.heading("Últimos 12 meses · Renda líquida registrada")
        page.incomeChart(report.incomeHistory)
        page.incomeTable(report.incomeHistory)
        page.note("Os últimos 12 meses incluem o mês em andamento. O gráfico usa os valores registrados. Meses sem valor conhecido ficam sem barra e aluguéis estimados ficam fora do realizado.")
    }

    private static func plan(_ snapshot: FinancialReportSnapshot, on page: Page) {
        page.begin("Plano de renda")
        guard let report = snapshot.plan, let settings = snapshot.portfolio.wealthState.plan else {
            page.note("Projeção indisponível. Confira e confirme a meta, o prazo e as premissas em Meu plano.")
            return
        }
        page.hero("Renda mensal desejada · Em reais de hoje", money(report.incomeGoal))
        let status = !report.issues.isEmpty ? "Dados a conferir" : report.isOnTrack ? "No caminho" : "Precisa de ajuste"
        page.row("Situação estimada", amount: status)
        page.row("Data da meta", amount: month(report.goalDate))
        page.row("Capital disponível na data da meta", amount: money(real(report.goalPeriod?.available)))
        page.row("Capital necessário na data da meta", amount: money(real(report.requiredAtGoal)))
        if let gap = real(report.gapAtGoal), gap > 0 { page.row("Quanto faltaria na data", amount: money(gap)) }
        if let extra = real(report.additionalMonthly), extra > 0 {
            page.row("Aporte extra estimado por mês até a meta", amount: money(extra))
        }
        if let first = report.firstShortfall {
            page.row("Primeiro mês estimado sem cobertura", amount: month(first))
        }
        page.row("Aporte mensal planejado", amount: money(report.plannedMonthly))
        page.heading("Patrimônio líquido projetado · Em reais de hoje")
        page.planChart(report)
        page.note("Retorno real de \(percent(Decimal(settings.realReturn))) ao ano. Taxa de renda real de \(percent(Decimal(settings.realIncomeRate))) ao ano. \(settings.withdrawals ? "O plano permite usar parte do capital." : "O plano busca preservar o capital.")")
        if !report.issues.isEmpty { page.note("A projeção usa os dados conhecidos. Consulte Meu plano para revisar as pendências.") }
        page.note("Cenário atual do plano cadastrado. Valores ilustrativos, sem garantia de resultado.")
    }

    private static func simulation(_ scenario: IncomeSimulation.Result, on page: Page) {
        page.begin("Simulação de renda futura")
        page.note("Cenário salvo no aparelho. Valores ilustrativos em reais de hoje.")
        if !scenario.missing.isEmpty { page.note("Estimativa parcial. Há premissas pendentes nesta simulação.") }
        if let first = scenario.months.first {
            page.hero("Renda conhecida no primeiro mês", money(first.total))
            page.row("Proventos disponíveis", amount: money(first.distributions))
            page.row("Parcelas de títulos", amount: money(first.installments))
            page.row("Vendas simuladas", amount: money(first.withdrawals))
        }
        page.heading("Primeiros 12 meses")
        for row in scenario.months.prefix(12) { page.row(month(row.date), amount: money(row.total)) }
        page.note("Parcelas e vendas podem consumir capital. O valor mensal depende das premissas do cenário.")
    }

    private static func real(_ value: Double?) -> Decimal? {
        guard let value, value.isFinite else { return nil }
        return Decimal(value)
    }

    private static func knownValue(_ assets: [JourneyAsset]) -> Decimal? {
        let values = assets.compactMap(\.value)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    private static func money(_ value: Decimal?) -> String {
        value.map(FinancialFormat.money) ?? "A conferir"
    }

    private static func percent(_ value: Decimal) -> String { FinancialFormat.number(value, digits: 1) + "%" }

    private static func date(_ value: Date) -> String {
        value.formatted(dateFormat.day(.twoDigits).month(.twoDigits).year())
    }

    private static func month(_ value: Date) -> String {
        value.formatted(dateFormat.month(.abbreviated).year())
    }

    private static let dateFormat = Date.FormatStyle(locale: FinancialFormat.brazil,
                                                     calendar: JourneyEngine.calendar,
                                                     timeZone: JourneyEngine.calendar.timeZone)

    @MainActor
    private final class Page {
        static let bounds = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        private let margin: CGFloat = 40
        private var width: CGFloat { Self.bounds.width - 2 * margin }
        private let ink = UIColor(Theme.ink)
        private let muted = UIColor(Theme.muted)
        private let midnight = UIColor(Theme.midnight)
        private let blue = UIColor(Theme.blue)
        private let cyan = UIColor(Theme.cyan)
        private let ice = UIColor(Theme.ice)
        private let border = UIColor(Theme.border)
        private let context: UIGraphicsPDFRendererContext
        private let report: FinancialReportSnapshot
        private var pageNumber = 0
        private var y: CGFloat = 0

        init(_ context: UIGraphicsPDFRendererContext, report: FinancialReportSnapshot) {
            self.context = context
            self.report = report
        }

        func begin(_ title: String) {
            context.beginPage()
            pageNumber += 1
            fill(Self.bounds, .white)
            fill(CGRect(x: 0, y: 0, width: Self.bounds.width, height: 126), midnight)
            text(report.isDemo ? "iNVEST   /   DEMONSTRAÇÃO" : "iNVEST   /   PRA VIVER DE RENDA", x: margin, y: 28,
                 width: 340, height: 15, size: 10, color: cyan, weight: .bold)
            text("CONFIDENCIAL", x: margin + 340, y: 28, width: width - 340, height: 15, size: 9,
                 color: .white, aligned: .right)
            text(title, x: margin, y: 49, width: width, height: 40, size: 31, color: .white, weight: .bold)
            text(report.title, x: margin, y: 94, width: width, height: 18, size: 12, color: ice)
            fill(CGRect(x: margin, y: 797, width: width, height: 1), border)
            text("Fonte: registros do iNVEST  ·  Emitido em " + date(report.now),
                 x: margin, y: 806, width: width - 30, height: 14, size: 9, color: muted)
            text(String(pageNumber), x: margin + width - 24, y: 806, width: 24, height: 14, size: 9,
                 color: midnight, weight: .bold, aligned: .right)
            y = 146
        }

        func reserve(_ height: CGFloat, continuation: String) {
            if y + height > 780 { begin(continuation) }
        }

        func hero(_ label: String, _ amount: String) {
            fill(CGRect(x: margin, y: y, width: width, height: 76), ice, radius: 12)
            text(label, x: margin + 16, y: y + 12, width: width - 32, height: 15, size: 11, color: muted, weight: .semibold)
            text(amount, x: margin + 16, y: y + 30, width: width - 32, height: 38, size: 29, color: midnight, weight: .bold)
            y += 86
        }

        func heading(_ title: String) {
            y += 10
            text(title, x: margin, y: y, width: width, height: 20, size: 14, color: midnight, weight: .bold)
            y += 24
        }

        func row(_ label: String, amount: String) {
            let labelWidth = width * 0.68
            text(label, x: margin, y: y + 3, width: labelWidth - 10, height: 15, size: 10, color: ink)
            text(amount, x: margin + labelWidth, y: y + 3, width: width - labelWidth, height: 15,
                 size: 10, color: midnight, weight: .semibold, aligned: .right)
            let step: CGFloat = 22
            fill(CGRect(x: margin, y: y + step - 1, width: width, height: 0.6), border)
            y += step
        }

        func note(_ message: String) {
            let font = UIFont.systemFont(ofSize: 10)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: muted]
            let value = NSAttributedString(string: message, attributes: attributes)
            let height = ceil(value.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                 options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
            value.draw(with: CGRect(x: margin, y: y + 5, width: width, height: height + 1),
                       options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            y += height + 10
        }

        func bar(_ title: String, share: Decimal, amount: String) {
            text(title, x: margin, y: y, width: width * 0.55, height: 16, size: 10, color: ink)
            text(amount + "   ·   " + percent(share * 100), x: margin + width * 0.55, y: y,
                 width: width * 0.45, height: 16, size: 10, color: midnight, weight: .semibold, aligned: .right)
            let track = CGRect(x: margin, y: y + 16, width: width, height: 5)
            fill(track, border, radius: 2)
            let fraction = CGFloat(FinancialFormat.double(share))
            if fraction.isFinite, fraction > 0 {
                fill(CGRect(x: track.minX, y: track.minY, width: width * min(fraction, 1), height: track.height), blue, radius: 2)
            }
            y += 29
        }

        func incomeChart(_ periods: [RealizedIncomePeriod]) {
            let values = periods.map { $0.net.map(FinancialFormat.double) }
            guard let range = chartRange(values.compactMap { $0 }, height: 83), !periods.isEmpty else {
                note("Ainda não há valores realizados conhecidos neste período.")
                return
            }
            let spacing = (width - 55) / CGFloat(periods.count)
            let zero = range(0)
            for (index, period) in periods.enumerated() {
                let x = margin + 55 + CGFloat(index) * spacing
                if let amount = values[index], amount.isFinite {
                    let top = range(amount)
                    fill(CGRect(x: x + 6, y: min(zero, top), width: spacing - 12,
                                height: max(1, abs(top - zero))), blue)
                }
                text(period.start.formatted(dateFormat.month(.twoDigits).year(.twoDigits)), x: x, y: y + 90, width: spacing, height: 12,
                     size: 8, color: muted, aligned: .center)
            }
            y += 111
        }

        func incomeTable(_ periods: [RealizedIncomePeriod]) {
            let blockWidth = (width - 20) / 2
            let rows = (periods.count + 1) / 2
            for column in 0..<2 {
                let x = margin + CGFloat(column) * (blockWidth + 20)
                let group = periods.dropFirst(column * rows).prefix(rows)
                for (index, values) in ([["Mês", "Líquido", "Aluguel recebido"]] + group.map {
                    [$0.start.formatted(dateFormat.month(.twoDigits).year()), money($0.net), money($0.rentReceived)]
                }).enumerated() {
                    let top = y + 17 * CGFloat(index)
                    text(values[0], x: x, y: top, width: 49, height: 14, size: 9, color: muted)
                    text(values[1], x: x + 50, y: top, width: 90, height: 14, size: 9,
                         color: ink, weight: .semibold, aligned: .right)
                    text(values[2], x: x + 145, y: top, width: blockWidth - 145, height: 14, size: 9,
                         color: ink, aligned: .right)
                    fill(CGRect(x: x, y: top + 14, width: blockWidth, height: 0.6), border)
                }
            }
            y += CGFloat(rows + 1) * 17
        }

        func planChart(_ report: StrategicPlanReport) {
            let values = report.periods.map(\.netWorth)
            guard values.count > 1, values.allSatisfy(\.isFinite),
                  let range = chartRange(values, height: 128) else { return }
            let chartX = margin + 55
            let chartWidth = width - 55
            let path = UIBezierPath()
            for (index, amount) in values.enumerated() {
                let point = CGPoint(x: chartX + chartWidth * CGFloat(index) / CGFloat(values.count - 1), y: range(amount))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            blue.setStroke()
            path.lineWidth = 2
            path.stroke()
            if let last = report.periods.last {
                text(month(report.referenceDate), x: chartX, y: y + 135, width: 132, height: 13, size: 9, color: muted)
                text(month(last.date), x: chartX + chartWidth - 132, y: y + 135, width: 132, height: 13,
                     size: 9, color: muted, aligned: .right)
            }
            y += 156
        }

        private func chartRange(_ values: [Double], height: CGFloat) -> ((Double) -> CGFloat)? {
            let known = values.filter(\.isFinite)
            guard let minimum = known.min(), let maximum = known.max() else { return nil }
            let low = min(0, minimum)
            let high = max(maximum, 0)
            let span = max(1, high - low)
            let origin = y + height
            let point: (Double) -> CGFloat = { origin - height * CGFloat(($0 - low) / span) }
            for tick in Set([low, 0, high]).sorted() {
                let position = point(tick)
                fill(CGRect(x: margin + 55, y: position, width: width - 55, height: 0.7), border)
                if tick == 0 || abs(position - point(0)) >= 15 {
                    text(axis(tick), x: margin, y: max(y, min(position - 5, y + height - 5)),
                         width: 50, height: 12, size: 8, color: muted)
                }
            }
            return point
        }

        private func axis(_ amount: Double) -> String {
            if abs(amount) >= 1_000_000 { return FinancialFormat.number(Decimal(amount / 1_000_000), digits: 1) + " mi" }
            if abs(amount) >= 1_000 { return FinancialFormat.number(Decimal(amount / 1_000), digits: 1) + " mil" }
            return FinancialFormat.number(Decimal(amount), digits: 1)
        }

        private func fill(_ rect: CGRect, _ color: UIColor, radius: CGFloat = 0) {
            color.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
        }

        private func text(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat,
                          size: CGFloat, color: UIColor, weight: UIFont.Weight = .regular,
                          aligned: NSTextAlignment = .left) {
            let style = NSMutableParagraphStyle()
            style.alignment = aligned
            style.lineBreakMode = .byTruncatingTail
            let line = value.split(whereSeparator: \.isNewline).joined(separator: " ")
            (line as NSString).draw(in: CGRect(x: x, y: y, width: width, height: height),
                                    withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight),
                                                     .foregroundColor: color, .paragraphStyle: style])
        }
    }
}
