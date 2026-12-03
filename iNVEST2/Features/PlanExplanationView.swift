import SwiftUI
import InvestCore
#if canImport(FoundationModels)
import FoundationModels
#endif

private enum ExplanationPiece: String, CaseIterable, Identifiable, Sendable {
    case diagnosis, available, monthly, rental, action
    var id: Self { self }

    var title: String {
        switch self {
        case .diagnosis: "Situação projetada"
        case .available: "Recursos disponíveis"
        case .monthly: "Aporte e renda"
        case .rental: "O papel dos imóveis"
        case .action: "Próximo passo"
        }
    }
}

private enum PlanQuestion: String, CaseIterable, Identifiable {
    case progress = "Estou no caminho?"
    case capital = "Por que o capital é menor que meu patrimônio?"
    case change = "O que posso testar para chegar à meta?"
    var id: Self { self }

    var explanation: [ExplanationPiece] {
        switch self {
        case .progress: [.diagnosis, .monthly, .action]
        case .capital: [.available, .rental, .action]
        case .change: [.monthly, .rental, .action]
        }
    }
}

struct PlanExplanationView: View {
    let report: StrategicPlanReport
    let hidden: Bool
    @State private var question = PlanQuestion.progress
    @State private var guidedOrder: (PlanQuestion, [ExplanationPiece])?

    var body: some View {
        Screen {
            Card {
                SectionHeading(title: "O que você quer entender?", caption: "Explicações com os cálculos do seu plano")
                ForEach(PlanQuestion.allCases) { option in
                    Button {
                        question = option
                    } label: {
                        Label(option.rawValue, systemImage: option == question ? "checkmark.circle.fill" : "circle")
                    }.buttonStyle(ActionSurfaceStyle()).accessibilityAddTraits(option == question ? .isSelected : [])
                }
            }
            Card {
                SectionHeading(title: question.rawValue, caption: nil)
                ForEach(guidedOrder?.0 == question ? guidedOrder?.1 ?? question.explanation : question.explanation) { part in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(part.title).font(.headline)
                        explanation(part)
                    }
                }
                if guidedOrder?.0 == question {
                    Text("Ordem da explicação organizada no aparelho com Apple Intelligence. Os valores vêm exclusivamente do cálculo do iNVEST.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            }
        }
        .navigationTitle("Entender meu plano").navigationBarTitleDisplayMode(.inline)
        .task(id: question) {
            let selected = question
            guidedOrder = nil
            #if canImport(FoundationModels)
            let status = !report.issues.isEmpty ? "review" : report.firstShortfall == nil ? "covered" : "shortfall"
            if #available(iOS 26.0, *), let order = await Self.organize(selected, status: status), !Task.isCancelled {
                guidedOrder = (selected, order)
            }
            #endif
        }
    }

    @ViewBuilder private func explanation(_ piece: ExplanationPiece) -> some View {
        switch piece {
        case .diagnosis:
            if !report.issues.isEmpty {
                Text("A projeção está parcial. Em Ver a conta, você encontra os dados que faltam.")
            } else if let shortfall = report.firstShortfall {
                Text("O primeiro mês em que os recursos projetados deixam parte das despesas sem cobertura é " + planMonthTitle(shortfall) + ".")
            } else {
                Text("As entradas e o capital projetados cobrem a meta até o fim do plano, nas premissas escolhidas.")
            }
        case .available:
            Text("O patrimônio líquido considera bens, caixa e dívidas. Para pagar despesas, o plano usa o caixa e os investimentos disponíveis na data. Um imóvel pode fazer parte do patrimônio e contribuir com o aluguel.")
            if let first = report.periods.first {
                PlanAmountRow(title: "Patrimônio líquido conhecido", value: Decimal(first.openingWealth), hidden: hidden)
                PlanAmountRow(title: "Capital disponível hoje", value: Decimal(first.available), hidden: hidden)
            }
        case .monthly:
            if let extra = report.additionalMonthly, extra > 0 {
                Text("Esse é o aumento estimado no aporte de cada mês até a meta. O valor a registrar ou aportar neste mês aparece separadamente no Resumo.")
                PlanAmountRow(title: "Aporte adicional estimado por mês", value: Decimal(extra), hidden: hidden)
            } else if report.firstShortfall != nil {
                Text("Para medir o efeito de uma mudança, experimente outro prazo, outro aporte ou um fluxo de renda em Simular mudanças.")
            } else {
                Text("Os aportes previstos cobrem a meta nas condições simuladas.")
            }
        case .rental:
            Text("O aluguel entra nos meses em que está previsto. O custo recorrente fica registrado à parte. Em uma venda simulada, o valor líquido sai do imóvel e entra como capital disponível na data informada.")
        case .action:
            Text(report.issues.isEmpty
                 ? "Abra Simular mudanças para comparar o aporte, o prazo ou o uso de um bem com seu cenário atual."
                 : "Abra Ver a conta para conferir avaliações, caixa e a disponibilidade dos investimentos.")
        }
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func organize(_ question: PlanQuestion, status: String) async -> [ExplanationPiece]? {
        let model = SystemLanguageModel.default
        guard model.isAvailable, model.supportsLocale(Locale(identifier: "pt_BR")) else { return nil }
        let pieces = question.explanation
        let codes = pieces.map(\.rawValue).joined(separator: ", ")
        let session = LanguageModelSession(model: model, instructions:
            "Organize tópicos de ajuda de um app. Responda apenas com a ordem dos códigos fornecidos. Use todos, sem repetir.")
        do {
            let result = try await session.respond(to: "Pergunta: \(question.rawValue) Estado: \(status). Códigos: \(codes)",
                                                   generating: ExplanationOrder.self)
            let order = result.content.codes.compactMap(ExplanationPiece.init(rawValue:))
            return result.content.codes.count == pieces.count && order.count == pieces.count
                && Set(order) == Set(pieces) ? order : nil
        } catch { return nil }
    }
    #endif
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable private struct ExplanationOrder {
    @Guide(description: "Todos os códigos fornecidos, uma vez cada. Use os códigos exatamente como recebidos.")
    var codes: [String]
}
#endif
