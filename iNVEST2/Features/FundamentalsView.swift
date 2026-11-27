import SwiftUI
import InvestCore

private enum FundamentalsState { case idle, loading, loaded(Fundamentals), failed(String) }

struct FundamentalsView: View {
    @Environment(InvestStore.self) private var store
    var initialSymbol = ""
    var initialRealEstate = false
    @State private var symbol = ""
    @State private var realEstate = false
    @State private var requestID: UUID?
    @State private var requestedSymbol = ""
    @State private var requestedRealEstate = false
    @State private var state: FundamentalsState = .idle
    @State private var selectedMetric: FundamentalMetric?
    var body: some View {
        Screen {
            PageHeading(eyebrow: "Análise dos ativos", title: "Além do preço.", subtitle: "Os números por trás de ações e fundos imobiliários.")
            Card {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                    TextField("Código, ex.: PETR4", text: $symbol).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.search).onSubmit { request() }
                }.padding(14).background(Theme.background, in: RoundedRectangle(cornerRadius: 14))
                Picker("Tipo de ativo", selection: $realEstate) { Text("Ações").tag(false); Text("FIIs").tag(true) }.pickerStyle(.segmented)
                PrimaryButton(title: "Consultar indicadores", icon: "viewfinder") { request() }
                HStack {
                    Text("Experimente").font(.caption).foregroundStyle(Theme.muted)
                    ForEach(["PETR4", "VALE3", "HGLG11"], id: \.self) { code in
                        Button(code) { symbol = code; realEstate = code == "HGLG11"; request() }.font(.caption.bold())
                    }
                }
            }
            switch state {
            case .idle:
                Card {
                    Image(systemName: "chart.bar.xaxis").font(.largeTitle.weight(.ultraLight)).foregroundStyle(Theme.blue)
                    SectionHeading(title: "Entenda antes de comparar", caption: "Consulte um ativo para explorar múltiplos, rendimentos e a referência das informações.")
                }
            case .loading:
                HStack { ProgressView(); Text("Buscando indicadores de \(requestedSymbol)…").font(.subheadline).foregroundStyle(Theme.muted) }.padding()
            case .failed(let message):
                Card {
                    Label("Consulta indisponível", systemImage: "wifi.exclamationmark").font(.headline).foregroundStyle(Theme.amber)
                    Text(message).font(.subheadline).foregroundStyle(Theme.muted)
                    Text("Alguns ativos exigem uma chave e um plano compatível. O acesso pode ser configurado em Ajustes.").font(.caption).foregroundStyle(Theme.muted)
                }
            case .loaded(let result): resultView(result)
            }
            Text("Os fundamentos têm a referência de cada divulgação financeira. Múltiplos e dividend yield são métricas históricas e não representam promessa de retorno.").font(.caption).foregroundStyle(Theme.muted)
        }.navigationTitle("Fundamentos").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if symbol.isEmpty, !initialSymbol.isEmpty { symbol = initialSymbol; realEstate = initialRealEstate; request() }
            }
            .task(id: requestID) {
                guard requestID != nil else { return }
                state = .loading
                do {
                    let result = try await MarketClient().fundamentals(symbol: requestedSymbol, realEstate: requestedRealEstate, token: store.token)
                    try Task.checkCancellation(); state = .loaded(result)
                } catch is CancellationError { return }
                catch { if !Task.isCancelled { state = .failed(error.localizedDescription) } }
            }
            .sheet(item: $selectedMetric) { MetricMethodView(metric: $0) }
    }
    private func resultView(_ result: Fundamentals) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(result.symbol).font(.system(.largeTitle, design: .rounded).weight(.semibold))
                    if let reference = result.referenceDate {
                        Text("\(result.isRealEstate ? "Referência" : "Último balanço disponível"): \(reference.formatted(date: .numeric, time: .omitted))").font(.caption).foregroundStyle(Theme.muted)
                    } else { Text("Referência financeira não informada pelo provedor").font(.caption).foregroundStyle(Theme.muted) }
                }
                Spacer(); Tag(text: "brapi")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                ForEach(result.metrics) { metric in
                    Button { selectedMetric = metric } label: {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack { Text(metric.title).font(.caption.weight(.medium)); Spacer(minLength: 2); Image(systemName: "info.circle").font(.caption2) }.foregroundStyle(Theme.muted)
                            Text(metric.formatted).font(.system(.title2, design: .rounded).weight(.semibold)).minimumScaleFactor(0.5).lineLimit(1).foregroundStyle(metric.value == nil ? Theme.muted : Theme.ink)
                        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 110).background(.white, in: RoundedRectangle(cornerRadius: 22))
                    }.buttonStyle(.plain).accessibilityLabel("\(metric.title), \(metric.formatted). Ver metodologia")
                }
            }
            Link(destination: result.sourceURL) { Label("Consultar dados na fonte", systemImage: "arrow.up.right.square").font(.subheadline.bold()) }
            Text("Consultado em \(result.fetchedAt.formatted(date: .numeric, time: .shortened))").font(.caption2).foregroundStyle(Theme.muted)
        }
    }
    private func request() {
        let code = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.range(of: "^[A-Z][A-Z0-9]{3}[0-9]{1,2}$", options: .regularExpression) != nil else { state = .failed("Informe um código válido, como PETR4 ou HGLG11."); return }
        requestedSymbol = code; requestedRealEstate = realEstate; requestID = UUID()
    }
}

private struct MetricMethodView: View {
    @Environment(\.dismiss) private var dismiss
    var metric: FundamentalMetric
    var body: some View {
        NavigationStack {
            Screen {
                PageHeading(eyebrow: "Metodologia", title: metric.title)
                Text(metric.formatted).font(.system(.largeTitle, design: .rounded).weight(.medium))
                Text(metric.explanation).font(.body).foregroundStyle(Theme.muted)
                Text("Compare métricas do mesmo setor e período, junto aos demais dados do ativo.").font(.caption).foregroundStyle(Theme.muted)
            }.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Entendi") { dismiss() } } }
        }.presentationDetents([.medium, .large])
    }
}
