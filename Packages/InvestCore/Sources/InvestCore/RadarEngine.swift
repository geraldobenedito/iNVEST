import Foundation

public struct AllocationRow: Identifiable, Sendable {
    public var assetClass: AssetClass
    public var value: Decimal
    public var currentPercent: Decimal
    public var targetPercent: Decimal
    public var adjustment: Decimal
    public var id: AssetClass { assetClass }
}

public struct RadarInsight: Identifiable, Sendable {
    public enum Priority: Int, Sendable { case attention, information, positive }
    public var id: String
    public var icon: String
    public var title: String
    public var detail: String
    public var priority: Priority
}

public enum RadarEngine {
    public static func allocation(_ portfolio: Portfolio) -> [AllocationRow] {
        AssetClass.allCases.map { kind in
            let value = portfolio.value(in: kind)
            let target = portfolio.targets.first { $0.assetClass == kind }?.percent ?? 0
            return AllocationRow(assetClass: kind, value: value,
                                 currentPercent: portfolio.total > 0 ? value / portfolio.total * 100 : 0,
                                 targetPercent: target, adjustment: portfolio.total * target / 100 - value)
        }
    }

    public static func monthlyIncome(_ portfolio: Portfolio, at date: Date = Date()) -> Decimal {
        let calendar = Calendar(identifier: .gregorian)
        return portfolio.movements.filter { IncomeEngine.isIncome($0) && calendar.isDate($0.date, equalTo: date, toGranularity: .month) }
            .compactMap(\.amount).reduce(0, +)
    }

    public static func insights(_ portfolio: Portfolio, now: Date = Date()) -> [RadarInsight] {
        guard !portfolio.positions.isEmpty else {
            return [.init(id: "start", icon: "tray.and.arrow.down", title: "Sua estratégia começa pela carteira",
                          detail: "Importe um extrato da B3 ou cadastre seus investimentos para gerar o radar.", priority: .information)]
        }
        var result: [RadarInsight] = []
        if portfolio.unpricedCount > 0 {
            result.append(.init(id: "missing", icon: "exclamationmark.triangle", title: "Patrimônio parcialmente avaliado",
                                detail: "\(portfolio.unpricedCount) \(portfolio.unpricedCount == 1 ? "posição sem valor atualizado" : "posições sem valor atualizado"). O total considera apenas os valores informados.", priority: .attention))
        }
        if let date = portfolio.lastPositionDate, now.timeIntervalSince(date) > 7 * 86_400 {
            result.append(.init(id: "stale", icon: "clock.arrow.circlepath", title: "Atualize sua base de referência",
                                detail: "Há posições com mais de 7 dias. Importe um extrato recente antes de revisar sua estratégia.", priority: .attention))
        }
        let pending = portfolio.orders.filter { $0.status == .planned || $0.status == .submitted }
        if !pending.isEmpty {
            result.append(.init(id: "pending", icon: "arrow.triangle.2.circlepath", title: "\(pending.count) \(pending.count == 1 ? "operação para acompanhar" : "operações para acompanhar")",
                                detail: "Confira execução e liquidação na corretora. Um plano não altera a custódia e não deve ser duplicado.", priority: .attention))
        }
        if portfolio.availableCash == nil {
            result.append(.init(id: "cash", icon: "banknote", title: "Caixa livre ainda não confirmado",
                                detail: "O valor acima da meta de uma classe não é dinheiro disponível. Confirme o saldo livre antes de planejar aportes.", priority: .information))
        } else if let date = portfolio.cashConfirmedAt, now.timeIntervalSince(date) > 86_400 {
            result.append(.init(id: "cashOld", icon: "banknote", title: "Revise o saldo livre informado",
                                detail: "A confirmação de caixa tem mais de um dia e pode não refletir operações recentes.", priority: .information))
        }
        if portfolio.total > 0 {
            let issuers = Dictionary(grouping: portfolio.positions.filter { !$0.issuer.isEmpty }, by: \.issuer)
                .mapValues { $0.compactMap(\.currentValue).reduce(Decimal.zero, +) }
            if let issuer = issuers.max(by: { $0.value < $1.value }), issuer.value / portfolio.total > Decimal(string: "0.25")! {
                result.append(.init(id: "issuer", icon: "building.columns", title: "Concentração em \(issuer.key)",
                                    detail: "\(FinancialFormat.number(issuer.value / portfolio.total * 100))% do patrimônio avaliado em um emissor. Revise o risco conjunto.", priority: .attention))
            }
            if let position = portfolio.positions.max(by: { ($0.currentValue ?? 0) < ($1.currentValue ?? 0) }),
               let value = position.currentValue, value / portfolio.total > Decimal(string: "0.20")! {
                result.append(.init(id: "asset", icon: "chart.pie", title: "Atenção ao peso de \(position.symbol)",
                                    detail: "A posição representa \(FinancialFormat.number(value / portfolio.total * 100))% do patrimônio avaliado.", priority: .attention))
            }
            for row in allocation(portfolio) where row.targetPercent > 0 && abs(row.currentPercent - row.targetPercent) >= 5 {
                result.append(.init(id: "allocation-\(row.id.rawValue)", icon: row.assetClass.icon,
                                    title: "\(row.assetClass.title) \(row.adjustment > 0 ? "abaixo" : "acima") da meta",
                                    detail: "Atual \(FinancialFormat.number(row.currentPercent))% · meta \(FinancialFormat.number(row.targetPercent))%. Diferença de \(FinancialFormat.money(abs(row.adjustment))). É um desvio de alocação, não uma ordem.", priority: .information))
            }
        }
        for position in portfolio.positions.sorted(by: { ($0.maturity ?? .distantFuture) < ($1.maturity ?? .distantFuture) }) {
            guard let maturity = position.maturity else { continue }
            let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: Calendar.current.startOfDay(for: maturity)).day ?? 0
            if (0...30).contains(days) {
                result.append(.init(id: "maturity-\(position.id)", icon: "calendar", title: days == 0 ? "\(position.symbol) vence hoje" : "\(position.symbol) vence em \(days) \(days == 1 ? "dia" : "dias")",
                                    detail: "Planeje o destino do resgate. O valor líquido e a disponibilidade precisam ser confirmados na instituição.", priority: .attention))
            }
        }
        result.append(.init(id: "basis", icon: "checkmark.shield", title: "Uma base clara para decidir",
                            detail: "Variação do patrimônio não é rentabilidade. Custos, fluxo de caixa e proventos precisam de histórico completo.", priority: .positive))
        return result.sorted { $0.priority.rawValue < $1.priority.rawValue }
    }
}
