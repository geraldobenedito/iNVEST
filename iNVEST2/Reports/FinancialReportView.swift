import CoreTransferable
import InvestCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct FinancialReportView: View {
    @Environment(InvestStore.self) private var store
    @State private var scope: FamilyScope
    @State private var report: FinancialReportFile?
    @State private var document: PDFDocument?
    @State private var generation: Task<Void, Never>?
    @State private var failed = false
    @State private var includeSimulation = false

    init(scope: FamilyScope) {
        _scope = State(initialValue: scope)
    }

    var body: some View {
        Group {
            if let report, let document, store.canReadSubscriptionArchive {
                PDFPreview(document: document)
                    .background(Theme.background)
                    .accessibilityIdentifier("financial-report-preview")
                    .safeAreaInset(edge: .bottom) {
                        ShareLink(item: report, preview: SharePreview("Relatório de patrimônio e renda")) {
                            Label("Salvar ou compartilhar PDF", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(ActionSurfaceStyle())
                        .accessibilityIdentifier("financial-report-share")
                        .padding(.horizontal, 20).padding(.vertical, 8)
                        .background(Theme.background)
                    }
            } else {
                Screen {
                    Card {
                        SectionHeading(title: "Patrimônio, renda e plano",
                                       caption: "Uma visão dos seus registros para guardar ou compartilhar.")
                        if let family = store.canonicalPortfolio.family, store.canReadSubscriptionArchive {
                            Picker("Visão do relatório", selection: $scope) {
                                Text(family.name).tag(FamilyScope.family)
                                ForEach(family.people.filter { !$0.inactive }) { person in
                                    Text(person.name).tag(FamilyScope.person(person.id))
                                }
                            }
                            Text("O plano familiar aparece na visão da família.")
                                .font(.caption).foregroundStyle(Theme.muted)
                        }
                        if scope == .family && store.retirement.simulation != nil {
                            Toggle("Incluir simulação de renda salva", isOn: $includeSimulation)
                        }
                        Label("O PDF contém valores financeiros, inclusive quando eles estão ocultos no app.", systemImage: "lock")
                            .font(.subheadline).foregroundStyle(Theme.muted)
                        if !store.canReadSubscriptionArchive {
                            Text("Confirme o acesso à carteira antes de exportar.")
                                .font(.subheadline)
                        } else if generation != nil {
                            ProgressView("Preparando relatório…")
                        } else {
                            PrimaryButton(title: "Gerar prévia do PDF", icon: "doc") { generate() }
                                .accessibilityIdentifier("financial-report-generate")
                        }
                    }
                }
            }
        }
        .navigationTitle("Relatório em PDF")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if report != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Nova prévia") { clearPreview() }
                }
            }
        }
        .task { store.scheduleJourney() }
        .onChange(of: store.subscriptionArchiveIdentity) { _, _ in clearPreview() }
        .onDisappear { clearPreview() }
        .alert("Não foi possível gerar o PDF", isPresented: $failed) {
            Button("Entendi", role: .cancel) {}
        } message: {
            Text("Tente gerar o relatório novamente.")
        }
    }

    private func generate() {
        guard generation == nil, let identity = store.subscriptionArchiveIdentity else { return }
        let source = store.canonicalPortfolio
        let now = Date()
        let selectedScope = scope
        let isDemo = store.isDemo
        let retirement = store.retirement.settings
        let simulation = includeSimulation && scope == .family ? store.retirement.simulation : nil
        generation = Task {
            let work = Task.detached(priority: .userInitiated) {
                FinancialReportSnapshot(portfolio: source, scope: selectedScope, now: now, isDemo: isDemo,
                                        retirement: retirement, simulation: simulation)
            }
            let snapshot = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            generation = nil
            guard store.subscriptionArchiveIdentity == identity else { return }
            let data = FinancialReportPDF.make(snapshot)
            guard let preview = PDFDocument(data: data), preview.pageCount > 0 else {
                failed = true
                return
            }
            document = preview
            report = FinancialReportFile(data: data, name: snapshot.fileName)
        }
    }

    private func clearPreview() {
        generation?.cancel()
        generation = nil
        document = nil
        report = nil
    }
}

private struct FinancialReportFile: Transferable {
    let data: Data
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { $0.data }
            .suggestedFileName { $0.name }
    }
}

private struct PDFPreview: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        view.backgroundColor = .secondarySystemBackground
        view.document = document
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document !== document { view.document = document }
    }
}
