//
//  CineMatchSituationSheet.swift
//  Cinechill_iOS
//

import SwiftUI

/// La feuille du scénario de la soirée : avec des enfants ou non, combien de temps, et où. Pour une série, aussi : combien de saisons on accepte.
///
/// Chaque réponse s'applique **au tap**, comme dans les réglages : refermer la
/// feuille d'un geste garde ce qu'on a choisi. « C'est bon » ne fait que la
/// refermer. Les plateformes des réglages sont cochées au départ ; en ajouter
/// ou en retirer ici ne vaut que pour CinéMatch.
struct CineMatchSituationSheet: View {
    let viewModel: CineMatchViewModel
    let onClose: () -> Void

    @Environment(MediaCatalog.self) private var catalog

    /// La hauteur du contenu, pour que la feuille s'arrête juste sous son
    /// bouton au lieu de couvrir l'écran ou de le rogner.
    @State private var contentHeight: CGFloat = 480
    @State private var bottomInset: CGFloat = 0
    /// Le répertoire n'a pas pu se charger : sans ce drapeau, le projecteur
    /// tournait sans fin à la place des plateformes.
    @State private var platformsFailed = false

    private var isSeries: Bool { viewModel.format == .series }

    private var platformSelection: Binding<Set<String>> {
        Binding(
            get: { Set(viewModel.situation.platformIDs) },
            set: { viewModel.choosePlatforms($0) }
        )
    }

    private var withChildren: Binding<Bool> {
        Binding(
            get: { viewModel.situation.company == .family },
            set: { isOn in apply { $0.company = isOn ? .family : .alone } }
        )
    }

    private var includesRentals: Binding<Bool> {
        Binding(
            get: { viewModel.situation.includesRentals },
            set: { isOn in apply { $0.includesRentals = isOn } }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Ce soir", bundle: .app)
                    .planTitle(22)
                    .foregroundStyle(Ink.ink)
                    .accessibilityAddTraits(.isHeader)

                children
                    .padding(.top, 18)

                question(isSeries
                    ? String(localized: "Des épisodes de quelle longueur ?", bundle: .app)
                    // La question de la watchlist, mot pour mot.
                    : String(localized: "Combien de temps ce soir ?", bundle: .app))
                    .padding(.top, 16)

                FlowLayout(spacing: 6) {
                    ForEach(CineMatchDuration.allCases, id: \.self) { duration in
                        PlanChip(
                            title: duration.scenarioLabel(series: isSeries),
                            isOn: viewModel.situation.duration == duration
                        ) {
                            apply { $0.duration = duration }
                        }
                    }
                }
                .padding(.top, 9)

                // L'ancienne seconde question des séries. Elle décrit la
                // soirée, pas l'envie : elle se règle ici, une fois, et vaut
                // pour toutes les recherches qui suivent.
                if isSeries {
                    question(String(localized: "Une série de quelle longueur ?", bundle: .app))
                        .padding(.top, 16)

                    FlowLayout(spacing: 6) {
                        ForEach(CineMatchEngagement.allCases, id: \.self) { engagement in
                            PlanChip(
                                title: engagement.scenarioLabel,
                                isOn: viewModel.situation.engagement == engagement
                            ) {
                                apply { $0.engagement = engagement }
                            }
                        }
                    }
                    .padding(.top, 9)
                }

                question(isSeries
                    ? String(localized: "Tu la regardes où ?", bundle: .app)
                    : String(localized: "Tu le regardes où ?", bundle: .app))
                    .padding(.top, 16)

                Text("Tu peux cocher des plateformes que tu n'as pas. Ce choix ne vaut que pour CinéMatch : tes réglages ne changent pas.", bundle: .app)
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)

                platforms
                    .padding(.top, 11)

                // TMDB ne connaît presque aucune série à louer.
                if !isSeries {
                    rentals
                        .padding(.top, 16)
                }

                PlanButton(title: String(localized: "C'est bon", bundle: .app)) {
                    onClose()
                }
                .padding(.top, 20)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 26)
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
        .background(CineMatchInk.ground2.ignoresSafeArea())
        .presentationDetents([.height(contentHeight + bottomInset)])
        .presentationDragIndicator(.visible)
        .presentationBackground(CineMatchInk.ground2)
        .task { await loadPlatforms() }
    }

    private func loadPlatforms() async {
        platformsFailed = false
        await catalog.loadIfNeeded()
        platformsFailed = catalog.platforms.isEmpty
    }

    private func question(_ text: String) -> some View {
        Text(text)
            .planFont(14, weight: .medium)
            .foregroundStyle(Ink.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// La seule compagnie qui change les propositions. « Seul » et « À
    /// plusieurs » donnaient les mêmes films (décision du 31 décembre 2026).
    private var children: some View {
        option(
            isOn: withChildren,
            title: String(localized: "Des enfants regardent", bundle: .app),
            detail: isSeries
                ? String(localized: "On écarte l'horreur et les séries interdites aux moins de 16 ans.", bundle: .app)
                : String(localized: "On écarte l'horreur et les films interdits aux moins de 16 ans.", bundle: .app)
        )
    }

    private var rentals: some View {
        option(
            isOn: includesRentals,
            title: String(localized: "Ajouter les films à louer", bundle: .app),
            detail: String(localized: "La location est payante. On te dit où louer.", bundle: .app)
        )
    }

    private func option(isOn: Binding<Bool>, title: String, detail: String) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 4) {
                question(title)
                Text(detail)
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Ink.light)
    }

    @ViewBuilder
    private var platforms: some View {
        if catalog.platforms.isEmpty && platformsFailed {
            HStack(spacing: 10) {
                Text("On n'a pas pu charger les plateformes.", bundle: .app)
                    .planFont(12.5)
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    Task { await loadPlatforms() }
                } label: {
                    Text("Réessayer", bundle: .app)
                        .planFont(13, weight: .semibold)
                        .foregroundStyle(Ink.ink)
                        .frame(minHeight: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.96))
            }
        } else if catalog.platforms.isEmpty {
            HStack(spacing: 10) {
                CinechillSpinner(size: 18)
                Text("Chargement des plateformes…", bundle: .app)
                    .planFont(12.5)
                    .foregroundStyle(Ink.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
        } else {
            PlatformGrid(platforms: catalog.platforms, selection: platformSelection, columns: 6)
        }
    }

    /// Une retouche de la situation, envoyée entière au modèle : il ne connaît
    /// qu'un seul point d'entrée pour elle.
    private func apply(_ change: (inout CineMatchSituation) -> Void) {
        var situation = viewModel.situation
        change(&situation)
        guard situation != viewModel.situation else { return }
        viewModel.updateSituation(situation)
    }
}

// MARK: - Les libellés du scénario

// Propriétés calculées et non tables statiques : la langue peut changer en
// cours de route, et une chaîne résolue une fois ne suivrait pas.

extension View {
    /// « Ce soir » ouvert depuis un écran sans résultat : la feuille se referme
    /// sur la même demande, relancée si un réglage a changé. L'écran renvoyait
    /// à l'accueil, et tout était à refaire.
    func cineMatchSituationRetry(_ viewModel: CineMatchViewModel, isPresented: Binding<Bool>) -> some View {
        modifier(CineMatchSituationRetry(viewModel: viewModel, isPresented: isPresented))
    }
}

private struct CineMatchSituationRetry: ViewModifier {
    let viewModel: CineMatchViewModel
    @Binding var isPresented: Bool

    @Environment(MediaCatalog.self) private var catalog
    @State private var before: CineMatchSituation?

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: retryIfChanged) {
            CineMatchSituationSheet(viewModel: viewModel, onClose: { isPresented = false })
                .environment(catalog)
                .onAppear { before = viewModel.situation }
        }
    }

    private func retryIfChanged() {
        guard let before, before != viewModel.situation else { return }
        Task { await viewModel.retry() }
    }
}

extension CineMatchEngagement {
    /// Le libellé de la puce, repris mot pour mot dans le bandeau de l'accueil.
    var scenarioLabel: String {
        switch self {
        case .mini: String(localized: "Mini-série", bundle: .app)
        case .season: String(localized: "Une saison", bundle: .app)
        case .long: String(localized: "Plusieurs saisons", bundle: .app)
        case .any: String(localized: "Peu importe", bundle: .app)
        }
    }
}

extension CineMatchDuration {
    /// Le libellé de la puce, repris mot pour mot dans le bandeau de l'accueil.
    /// Côté séries, la durée est celle d'un épisode, sur les paliers du
    /// serveur : moins d'une demi-heure, entre une demi-heure et une heure,
    /// une heure et plus.
    func scenarioLabel(series: Bool) -> String {
        switch (self, series) {
        case (.short, false): String(localized: "< 1 h 30", bundle: .app)
        case (.medium, false): String(localized: "1 h 30 – 2 h", bundle: .app)
        case (.long, false): String(localized: "2 h +", bundle: .app)
        case (.short, true): String(localized: "< 30 min", bundle: .app)
        case (.medium, true): String(localized: "30 min – 1 h", bundle: .app)
        case (.long, true): String(localized: "1 h +", bundle: .app)
        case (.any, _): String(localized: "Peu importe", bundle: .app)
        }
    }
}
