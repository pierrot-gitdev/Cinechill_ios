//
//  SearchFilters.swift
//  Cinechill_iOS
//

import SwiftUI

/// Les trois filtres, sous les portées : date, genre, pays.
///
/// Un filtre posé ne se remplit pas : sa valeur remplace son nom, et le filet
/// dessous passe à l'encre pleine, comme celui du champ de recherche. Les
/// puces pleines restent aux portées, juste au-dessus.
struct SearchFilterBar: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    let filters: TitleFilters
    let onOpen: (SearchFilterKind) -> Void

    var body: some View {
        // Aux tailles d'accessibilité, trois colonnes ne montreraient plus que
        // deux lettres de chaque valeur.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 0))
            : AnyLayout(HStackLayout(spacing: Metrics.gutter))
        layout {
            ForEach(SearchFilterKind.allCases) { kind in
                button(kind)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
    }

    private func button(_ kind: SearchFilterKind) -> some View {
        let value = filters.label(for: kind)
        return Button {
            onOpen(kind)
        } label: {
            HStack(spacing: 6) {
                Text(value ?? kind.title)
                    .planFont(13, weight: value == nil ? .regular : .semibold)
                    .monospacedDigit()
                    .foregroundStyle(value == nil ? Ink.ink2 : Ink.paper)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .planFont(9, weight: .semibold)
                    .foregroundStyle(Ink.ink3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Metrics.control)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(value == nil ? Ink.rule : Ink.ink)
                    .frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle())
        .accessibilityLabel(kind.title)
        .accessibilityValue(value ?? "")
    }
}

/// La feuille d'un filtre. Chaque choix s'applique au toucher, derrière elle ;
/// le bouton dit combien de titres attendent, et ne fait que la refermer.
struct SearchFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    let kind: SearchFilterKind
    let model: SearchViewModel

    /// La hauteur du contenu, pour s'arrêter juste sous le bouton.
    @State private var contentHeight: CGFloat = 460
    @State private var bottomInset: CGFloat = 0
    @State private var countryQuery = ""

    private var type: MediaType { model.scope.mediaType ?? .movie }
    private var filters: TitleFilters { model.filters }

    var body: some View {
        Group {
            switch kind {
            case .date, .genre: fittedSheet
            case .country: countrySheet
            }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(Ink.ground2)
    }

    // MARK: - Date et genre : la feuille suit son contenu

    private var fittedSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if kind == .date {
                    dateChoices
                } else {
                    genreChoices
                }
                closeButton
                    .padding(.top, 20)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 22)
            .padding(.bottom, 16)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                contentHeight = height
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.bottom
        } action: { inset in
            bottomInset = inset
        }
        .presentationDetents([.height(contentHeight + bottomInset)])
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(question)
                    .planTitle(22)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if filters.isSet(kind) {
                    SearchTextLink(title: String(localized: "Retirer", bundle: .app)) {
                        model.updateFilters { $0.clear(kind) }
                    }
                }
            }
            .frame(minHeight: Metrics.control)

            if let note {
                Text(note)
                    .planFont(13.5)
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var question: String {
        switch (kind, type) {
        case (.date, .movie): String(localized: "Il est sorti quand ?", bundle: .app)
        case (.date, .tv): String(localized: "Elle est sortie quand ?", bundle: .app)
        case (.genre, .movie): String(localized: "Quel genre de film ?", bundle: .app)
        case (.genre, .tv): String(localized: "Quel genre de série ?", bundle: .app)
        case (.country, .movie): String(localized: "Il vient de quel pays ?", bundle: .app)
        case (.country, .tv): String(localized: "Elle vient de quel pays ?", bundle: .app)
        }
    }

    private var note: String? {
        switch (kind, type) {
        case (.date, _): nil
        case (.genre, .movie):
            String(localized: "Si tu en choisis plusieurs, le film doit les avoir tous.", bundle: .app)
        case (.genre, .tv):
            String(localized: "Si tu en choisis plusieurs, la série doit les avoir tous.", bundle: .app)
        case (.country, _):
            String(localized: "Tu peux en cocher plusieurs si tu hésites.", bundle: .app)
        }
    }

    /// Trois décennies par rangée, moins quand le texte agrandi ne tient plus.
    private var periodColumns: Int {
        if typeSize.isAccessibilitySize { return 1 }
        return typeSize >= .xxLarge ? 2 : 3
    }

    private var dateChoices: some View {
        VStack(spacing: 18) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: periodColumns),
                spacing: 14
            ) {
                ForEach(SearchPeriod.all) { period in
                    PlanChip(title: period.title, isOn: filters.covers(period), fillsWidth: true) {
                        model.updateFilters { $0.toggle(period) }
                    }
                }
            }
            .padding(.top, 12)

            YearWheels(years: filters.years) { range in
                model.updateFilters { $0.setYears(range) }
            }
        }
    }

    private var genreChoices: some View {
        FlowLayout(spacing: 8) {
            ForEach(SearchGenre.allCases.filter { $0.tmdbID(for: type) != nil }) { genre in
                PlanChip(title: genre.title, isOn: filters.genres.contains(genre)) {
                    model.updateFilters { $0.toggle(genre) }
                }
                // La cible d'une puce déborde de 7 pt : sans cette place, deux
                // rangées se disputeraient les touchers.
                .padding(.vertical, 3)
            }
        }
        .padding(.top, 14)
    }

    // MARK: - Pays : une liste, haute

    private var countrySheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, Metrics.margin)

            HallSearchField(
                placeholder: String(localized: "Chercher un pays", bundle: .app),
                text: $countryQuery
            )
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 10)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    countries
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.immediately)

            closeButton
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 12)
                .padding(.bottom, 16)
        }
        .padding(.top, 22)
        .presentationDetents([.fraction(0.8), .large])
    }

    @ViewBuilder
    private var countries: some View {
        if countryQuery.trimmingCharacters(in: .whitespaces).isEmpty {
            sectionTitle(String(localized: "Les plus courants", bundle: .app))
            ForEach(SearchCountry.common, id: \.self) { countryRow($0) }
            sectionTitle(String(localized: "Tous les pays", bundle: .app))
            ForEach(SearchCountry.sortedOthers, id: \.self) { countryRow($0) }
        } else {
            let found = SearchCountry.matching(countryQuery)
            if found.isEmpty {
                Text("Aucun pays à ce nom.", bundle: .app)
                    .planFont(13.5)
                    .foregroundStyle(Ink.ink2)
                    .padding(.top, 18)
            }
            ForEach(found, id: \.self) { countryRow($0) }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .planLabel()
            .foregroundStyle(Ink.ink2)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 18)
            .padding(.bottom, 4)
    }

    private func countryRow(_ code: String) -> some View {
        let isOn = filters.countries.contains(code)
        return Button {
            model.updateFilters { $0.toggleCountry(code) }
        } label: {
            HStack(spacing: 12) {
                Text(SearchCountry.name(code))
                    .planFont(15, weight: isOn ? .semibold : .regular)
                    .foregroundStyle(isOn ? Ink.paper : Ink.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isOn {
                    Image(systemName: "checkmark")
                        .planFont(13, weight: .semibold)
                        .foregroundStyle(Ink.light)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 46)
            .overlay(alignment: .bottom) { PlanEdge() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    // MARK: - Le bouton

    /// Le compte n'est donné que quand il est connu. Pendant l'appel, le bouton
    /// reste utilisable : on peut vouloir refermer sans attendre.
    private var closeButton: some View {
        let foundNothing = !filters.isEmpty && model.browser.total == 0
        return PlanButton(title: closeTitle, isEnabled: !foundNothing) { dismiss() }
    }

    private var closeTitle: String {
        if filters.isEmpty { return String(localized: "Fermer", bundle: .app) }
        guard let total = model.browser.total else {
            return type == .movie
                ? String(localized: "Voir les films", bundle: .app)
                : String(localized: "Voir les séries", bundle: .app)
        }
        if total == 0 {
            return type == .movie
                ? String(localized: "Aucun film avec ce choix", bundle: .app)
                : String(localized: "Aucune série avec ce choix", bundle: .app)
        }
        return TitleCount.see(total, type)
    }
}

/// De quelle année à quelle année : deux molettes, pour qui sait mieux qu'à
/// dix ans près. Elles suivent la décennie touchée au-dessus.
private struct YearWheels: View {
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 120

    let years: ClosedRange<Int>?
    let onChange: (ClosedRange<Int>) -> Void

    private var first: Int { years?.lowerBound ?? SearchPeriod.firstYear }
    private var last: Int { years?.upperBound ?? SearchPeriod.currentYear }

    var body: some View {
        HStack(spacing: 12) {
            Text("De", bundle: .app)
                .planFont(14)
                .foregroundStyle(Ink.ink2)
                .accessibilityHidden(true)
            // Une borne qui dépasse l'autre l'emmène avec elle.
            wheel(
                String(localized: "Première année", bundle: .app),
                selection: Binding(get: { first }, set: { onChange($0 ... max($0, last)) })
            )
            Text("à", bundle: .app)
                .planFont(14)
                .foregroundStyle(Ink.ink2)
                .accessibilityHidden(true)
            wheel(
                String(localized: "Dernière année", bundle: .app),
                selection: Binding(get: { last }, set: { onChange(min($0, first) ... $0) })
            )
        }
    }

    private func wheel(_ label: String, selection: Binding<Int>) -> some View {
        Picker(label, selection: selection) {
            ForEach(SearchPeriod.firstYear ... SearchPeriod.currentYear, id: \.self) { year in
                Text(verbatim: String(year))
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink)
                    .tag(year)
            }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .frame(maxWidth: .infinity)
        .frame(height: min(height, 200))
        .clipped()
        // La molette du système garde une cible plus haute que son dessin, et
        // volerait les touchers des décennies.
        .contentShape(Rectangle())
    }
}

/// Un lien de texte souligné, à 44 pt de cible.
struct SearchTextLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .planFont(12.5)
                .foregroundStyle(Ink.ink2)
                .underline(color: Ink.ruleSet)
                .frame(minHeight: Metrics.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle())
    }
}

/// « 16 films », « 12 430 séries ». Au-delà de 999, le nombre est écrit avec le
/// séparateur de la langue choisie, que `%lld` ne pose pas.
enum TitleCount {
    static func text(_ count: Int, _ type: MediaType) -> String {
        if count >= 1000 {
            let formatted = format(count)
            return type == .movie
                ? String(localized: "\(formatted) films", bundle: .app)
                : String(localized: "\(formatted) séries", bundle: .app)
        }
        return type == .movie
            ? String(localized: "\(count) films", bundle: .app)
            : String(localized: "\(count) séries", bundle: .app)
    }

    static func see(_ count: Int, _ type: MediaType) -> String {
        if count >= 1000 {
            let formatted = format(count)
            return type == .movie
                ? String(localized: "Voir les \(formatted) films", bundle: .app)
                : String(localized: "Voir les \(formatted) séries", bundle: .app)
        }
        return type == .movie
            ? String(localized: "Voir les \(count) films", bundle: .app)
            : String(localized: "Voir les \(count) séries", bundle: .app)
    }

    private static func format(_ count: Int) -> String {
        count.formatted(.number.locale(AppLanguage.current.locale))
    }
}
