//
//  LibraryToolbar.swift
//  Cinechill_iOS
//

import SwiftUI

/// Les feuilles ouvertes depuis la barre d'outils.
enum LibrarySheet: String, Identifiable {
    case filters, axis
    var id: String { rawValue }
}

/// La barre de la watchlist et de la galerie. Elle reste en haut quand on fait
/// défiler : les puces au-dessus, puis le rangement et les outils. La recherche
/// prend la place de la seconde ligne.
struct LibraryToolbar<Model: LibraryBrowsing>: View {
    let model: Model
    @Binding var sheet: LibrarySheet?
    /// « Chercher dans ta galerie », pour VoiceOver.
    let searchLabel: String
    var searchPrompt = String(localized: "Un titre", bundle: .app)
    var isLoading = false
    var onAdd: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            chips
            if model.isSearching {
                searchRow
            } else {
                toolRow
            }
            PlanEdge()
        }
        .background(PlanGround())
        .background { coverAbove }
    }

    /// Une fois la barre collée, les affiches passées dessous réapparaissaient
    /// derrière l'en-tête, dont le voile est transparent en bas. Le fond de la
    /// barre monte alors jusqu'au bord de l'écran. Il arrive en fondu sur les
    /// derniers points, pour ne pas éteindre d'un coup ce qui la précède.
    private var coverAbove: some View {
        GeometryReader { proxy in
            let gap = proxy.frame(in: .scrollView).minY
            PlanGround()
                .frame(height: Self.coverHeight)
                .offset(y: -Self.coverHeight)
                .opacity(1 - min(max(gap / 24, 0), 1))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Plus haut que l'en-tête et l'encoche réunis.
    private static var coverHeight: CGFloat { 220 }

    // MARK: - Puces

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                LibraryChip(title: String(localized: "Filtres", bundle: .app), icon: "slider.horizontal.3") {
                    sheet = .filters
                }
                ForEach(model.activeOptions) { option in
                    LibraryChip(
                        title: option.title, count: option.count, isOn: true, removes: true, action: option.toggle
                    )
                }
                ForEach(model.quickOptions) { option in
                    LibraryChip(title: option.title, count: option.count, isOn: option.isOn, action: option.toggle)
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 6)
        }
    }

    // MARK: - Rangement et outils

    private var toolRow: some View {
        // Au texte agrandi, quatre outils ne laissent plus lire le rangement.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            Button {
                sheet = .axis
            } label: {
                HStack(spacing: 6) {
                    Text("Rangé par : \(model.axisLabel.lowercased(with: AppLanguage.current.locale))", bundle: .app)
                        .planFont(13)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Image(systemName: "chevron.down")
                        .planFont(9, weight: .semibold)
                        .accessibilityHidden(true)
                    if isLoading {
                        CinechillSpinner(size: 13)
                    }
                }
                .foregroundStyle(Ink.ink)
                .frame(minHeight: Metrics.control)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle())

            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }

            HStack(spacing: 0) {
                tool("magnifyingglass", searchLabel) { model.isSearching = true }
                tool(
                    model.isGrid ? "rectangle.grid.1x2" : "square.grid.3x3",
                    model.isGrid
                        ? String(localized: "Afficher en rangées", bundle: .app)
                        : String(localized: "Afficher en grille", bundle: .app)
                ) { model.isGrid.toggle() }
                tool("checkmark.circle", String(localized: "Sélectionner plusieurs titres", bundle: .app)) {
                    model.isSelecting = true
                }
                .disabled(model.isSelecting)
                .opacity(model.isSelecting ? 0.4 : 1)
                if let onAdd {
                    tool("plus", String(localized: "Ajouter un film", bundle: .app), action: onAdd)
                }
            }
            // Le dessin de la dernière icône s'aligne sur la marge, pas sa cible.
            .padding(typeSize.isAccessibilitySize ? .leading : .trailing, -13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 4)
    }

    private func tool(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular)) // une icône d'outil garde sa taille
                .foregroundStyle(Ink.ink2)
                .frame(width: Metrics.control, height: Metrics.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.92))
        .accessibilityLabel(label)
    }

    // MARK: - Recherche

    private var searchRow: some View {
        HStack(spacing: 8) {
            HallSearchField(
                placeholder: searchPrompt,
                text: Binding(get: { model.filters.query }, set: { model.filters.query = $0 }),
                focusesOnAppear: true
            )
            .accessibilityLabel(searchLabel)

            SearchTextLink(title: String(localized: "Fermer", bundle: .app)) { model.stopSearching() }
                .fixedSize()
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 8)
    }
}

/// Une puce de la barre : un compte à droite, ou la croix qui l'enlève.
private struct LibraryChip: View {
    let title: String
    var icon: String?
    var count: Int?
    var isOn = false
    var removes = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon).planFont(11)
                }
                Text(title)
                    .planFont(12.5, weight: isOn ? .semibold : .regular)
                if let count {
                    Text(verbatim: count.formatted(.number.locale(AppLanguage.current.locale)))
                        .planFont(11.5)
                        .monospacedDigit()
                        .opacity(0.75)
                }
                if removes {
                    Image(systemName: "xmark").planFont(8.5, weight: .semibold)
                }
            }
            .foregroundStyle(isOn ? Ink.ground : Ink.ink2)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                if isOn {
                    shape.fill(Ink.ink)
                } else {
                    shape.strokeBorder(Ink.ruleSet, lineWidth: 1)
                }
            }
            .frame(minHeight: Metrics.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(removes ? String(localized: "Retirer le filtre \(title)", bundle: .app) : title)
        .accessibilityValue(count.map { String(localized: "\($0) titres", bundle: .app) } ?? "")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Feuilles

extension View {
    /// Les feuilles de la barre, posées sur l'écran et non sur elle : la barre
    /// vit dans une liste qui se redessine à chaque choix.
    func librarySheets<Model: LibraryBrowsing>(_ model: Model, sheet: Binding<LibrarySheet?>) -> some View {
        self.sheet(item: sheet) { opened in
            switch opened {
            case .filters:
                LibraryFilterSheet(model: model)
            case .axis:
                LibraryChoiceSheet(title: String(localized: "Ranger par", bundle: .app)) { model.axisOptions }
            }
        }
    }
}

/// Une feuille à la hauteur de son contenu, avec un bas qui reste visible.
struct LibraryFittedSheet<Content: View, Footer: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    @State private var contentHeight: CGFloat = 320
    @State private var footerHeight: CGFloat = 0
    @State private var bottomInset: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Metrics.margin)
                    .padding(.top, 26)
                    .padding(.bottom, 14)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)

            footer
                .padding(.horizontal, Metrics.margin)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        .presentationDetents([.height(contentHeight + footerHeight + bottomInset)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Ink.ground2)
    }
}

/// Un choix parmi quelques lignes : le toucher l'applique et referme.
struct LibraryChoiceSheet: View {
    let title: String
    let options: () -> [LibraryOption]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LibraryFittedSheet {
            VStack(alignment: .leading, spacing: 0) {
                LibrarySheetTitle(title)
                    .padding(.bottom, 8)
                ForEach(options()) { option in
                    Button {
                        if !option.isOn { option.toggle() }
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Text(option.title)
                                .planFont(15, weight: option.isOn ? .semibold : .regular)
                                .foregroundStyle(option.isOn ? Ink.paper : Ink.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if option.isOn {
                                Image(systemName: "checkmark")
                                    .planFont(13, weight: .semibold)
                                    .foregroundStyle(Ink.light)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: 50)
                        .overlay(alignment: .bottom) { PlanEdge() }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableScaleStyle(scale: 0.985))
                    .accessibilityAddTraits(option.isOn ? .isSelected : [])
                }
            }
        } footer: {
            EmptyView()
        }
    }
}

struct LibrarySheetTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .planTitle(22)
            .foregroundStyle(Ink.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: Metrics.control)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Tous les filtres. La liste derrière suit chaque choix, le bouton dit combien
/// de titres restent.
private struct LibraryFilterSheet<Model: LibraryBrowsing>: View {
    let model: Model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LibraryFittedSheet {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    LibrarySheetTitle(String(localized: "Filtres", bundle: .app))
                    Spacer(minLength: 0)
                    if model.isFiltered {
                        SearchTextLink(title: String(localized: "Tout effacer", bundle: .app)) { model.clearFilters() }
                    }
                }
                ForEach(model.filterSections) { section in
                    Text(section.title)
                        .planLabel()
                        .foregroundStyle(Ink.ink2)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 20)
                        .padding(.bottom, 12)
                    FlowLayout(spacing: 8) {
                        ForEach(section.options) { option in
                            LibrarySheetChip(option: option)
                                .padding(.vertical, 3)
                        }
                    }
                }
            }
        } footer: {
            PlanButton(title: closeTitle, isEnabled: model.matchCount > 0) { dismiss() }
                .padding(.top, 12)
                .padding(.bottom, 16)
        }
    }

    private var closeTitle: String {
        model.matchCount == 0
            ? String(localized: "Aucun titre avec ce choix", bundle: .app)
            : String(localized: "Voir \(model.matchCount) titres", bundle: .app)
    }
}

/// Une puce de la feuille, avec le logo quand c'est une plateforme.
private struct LibrarySheetChip: View {
    let option: LibraryOption

    var body: some View {
        if let logo = option.logoURL {
            Button(action: option.toggle) {
                HStack(spacing: 8) {
                    PosterImageView(url: logo)
                        .frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                        .accessibilityHidden(true)
                    Text(option.title)
                        .planFont(12.5, weight: option.isOn ? .semibold : .regular)
                        .lineLimit(1)
                }
                .foregroundStyle(option.isOn ? Ink.ground : Ink.ink2)
                .padding(.leading, 7)
                .padding(.trailing, 12)
                .padding(.vertical, 6)
                .background {
                    let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    if option.isOn {
                        shape.fill(Ink.ink)
                    } else {
                        shape.strokeBorder(Ink.ruleSet, lineWidth: 1)
                    }
                }
                .contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(PressableScaleStyle(scale: 0.96))
            .accessibilityAddTraits(option.isOn ? .isSelected : [])
        } else {
            PlanChip(title: option.title, isOn: option.isOn, action: option.toggle)
        }
    }
}
