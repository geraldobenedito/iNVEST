import InvestCore
import SwiftUI

struct ContributionReferenceView: View {
    @Environment(InvestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let ownerID: String
    @Binding var selection: Movement?
    @State private var query = ""
    @State private var period: Period = .all
    @State private var kind: MovementKind?
    @State private var institution: String?
    @State private var filtersExpanded = false
    @State private var index: SearchIndex?

    private enum Period: String, CaseIterable {
        case all = "Todo o histórico"
        case last30 = "Últimos 30 dias"
        case last90 = "Últimos 90 dias"
        case thisYear = "Este ano"

        func start(from now: Date) -> Date? {
            let calendar = JourneyEngine.calendar
            let today = calendar.startOfDay(for: now)
            switch self {
            case .all: return nil
            case .last30: return calendar.date(byAdding: .day, value: -29, to: today)
            case .last90: return calendar.date(byAdding: .day, value: -89, to: today)
            case .thisYear: return calendar.dateInterval(of: .year, for: today)?.start
            }
        }
    }

    private struct Input: Equatable, Sendable {
        let revision: Int
        let hideValues: Bool
    }

    private struct SearchIndex: Sendable {
        struct Entry: Sendable {
            let movement: Movement
            let searchText: String
        }

        let input: Input
        let entries: [Entry]
        let institutions: [String]

        nonisolated init(portfolio: Portfolio, ownerID: String, input: Input) {
            let family = portfolio.family
            let candidates = portfolio.movements.filter { movement in
                guard movement.isContributionReference else { return false }
                return family == nil || (family?.assignments["movement:" + movement.id]?.contains { $0.personID == ownerID } == true)
            }.sorted { left, right in
                left.date == right.date ? left.id < right.id : left.date > right.date
            }
            entries = candidates.map { movement in
                var fields = [movement.description, movement.symbol, movement.institution]
                if !input.hideValues, let amount = movement.amount {
                    let money = FinancialFormat.money(amount)
                    fields.append(money)
                    fields.append(money.replacingOccurrences(of: ".", with: ""))
                    fields.append(FinancialFormat.editable(amount))
                }
                return Entry(movement: movement, searchText: Self.fold(fields.joined(separator: " ")))
            }
            institutions = Set(candidates.map(\.institution).filter { !$0.isEmpty })
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            self.input = input
        }

        nonisolated static func fold(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: FinancialFormat.brazil)
        }
    }

    private var hasFilters: Bool { period != .all || kind != nil || institution != nil }

    var body: some View {
        let input = Input(revision: store.portfolioRevision, hideValues: store.hideValues)
        NavigationStack {
            List {
                if let index, index.input == input {
                    filters(index.institutions)
                    results(index)
                } else {
                    ProgressView("Preparando extrato…")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: input.hideValues ? "Descrição, ativo ou instituição" : "Descrição, ativo, instituição ou valor")
            .navigationTitle("Buscar no extrato")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sem referência") { choose(nil) }
                }
            }
        }
        .task(id: input) {
            let portfolio = store.canonicalPortfolio
            let owner = ownerID
            let worker = Task.detached(priority: .userInitiated) {
                SearchIndex(portfolio: portfolio, ownerID: owner, input: input)
            }
            let next = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            index = next
            if let institution, !next.institutions.contains(institution) { self.institution = nil }
        }
    }

    private func filters(_ institutions: [String]) -> some View {
        Section {
            DisclosureGroup(isExpanded: $filtersExpanded) {
                Picker("Período", selection: $period) {
                    ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.menu).frame(minHeight: 44).accessibilityIdentifier("contribution-filter-period")
                Picker("Tipo", selection: $kind) {
                    Text("Todos os tipos").tag(nil as MovementKind?)
                    Text("Transferências").tag(MovementKind.transfer as MovementKind?)
                    Text("Outras movimentações").tag(MovementKind.other as MovementKind?)
                }.pickerStyle(.menu).frame(minHeight: 44)
                if !institutions.isEmpty {
                    Picker("Instituição", selection: $institution) {
                        Text("Todas as instituições").tag(nil as String?)
                        ForEach(institutions, id: \.self) { Text($0).tag(Optional($0)) }
                    }.pickerStyle(.menu).frame(minHeight: 44)
                }
                if hasFilters {
                    Button("Limpar filtros") {
                        period = .all
                        kind = nil
                        institution = nil
                    }.frame(minHeight: 44)
                }
            } label: {
                Label(hasFilters ? "Filtros ativos" : "Filtros", systemImage: "line.3.horizontal.decrease")
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("contribution-reference-filters")
            }
        }
    }

    private func results(_ index: SearchIndex) -> some View {
        let tokens = SearchIndex.fold(query).split(whereSeparator: \.isWhitespace)
        let start = period.start(from: Date())
        let matches = index.entries.lazy.filter { entry in
            let movement = entry.movement
            return (start.map { movement.date >= $0 } ?? true)
                && (kind == nil || movement.kind == kind)
                && (institution == nil || movement.institution == institution)
                && tokens.allSatisfy { entry.searchText.contains($0) }
        }.map(\.movement)
        let rows = Array(matches)
        return Section {
            if rows.isEmpty {
                if index.entries.isEmpty {
                    Text("Nenhuma movimentação disponível para vincular.")
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Nenhuma referência encontrada").font(.subheadline.bold())
                        Text("Tente outro termo ou ajuste os filtros.").font(.caption)
                    }
                }
            } else {
                ForEach(rows) { movement in
                    Button {
                        choose(movement)
                    } label: {
                        HStack(spacing: 12) {
                            ContributionReferenceRow(movement: movement, hideValues: index.input.hideValues)
                            if selection?.id == movement.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.blue)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("contribution-reference-" + movement.id)
                    .accessibilityAddTraits(selection?.id == movement.id ? .isSelected : [])
                }
            }
        } header: {
            Text("Mais recentes primeiro")
        }
    }

    private func choose(_ movement: Movement?) {
        selection = movement
        dismiss()
    }
}

struct ContributionReferenceRow: View {
    let movement: Movement
    let hideValues: Bool

    private var detail: String {
        [movement.symbol, movement.institution].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(movement.description.isEmpty ? movement.kind.title : movement.description)
                .font(.subheadline.weight(.semibold))
            if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            Text(movement.date.formatted(date: .numeric, time: .omitted))
                .font(.caption).foregroundStyle(.secondary)
            if let amount = movement.amount {
                Text(FinancialFormat.money(amount)).font(.caption.weight(.medium)).moneyPrivacy(hideValues)
            }
        }
    }
}

extension Movement {
    nonisolated var isContributionReference: Bool { kind == .transfer || kind == .other }
}
