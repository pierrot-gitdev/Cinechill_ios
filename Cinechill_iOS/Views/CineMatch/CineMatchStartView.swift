//
//  CineMatchStartView.swift
//  Cinechill_iOS
//

import SwiftUI

/// Le départ de CinéMatch : un style, un de ses films comme point de départ,
/// ce qu'on veut en retrouver (ou, sans fiche pour ce film, un second film),
/// puis « Comme Heat, mais… ? ». Quatre touchers au plus, rien à écrire ;
/// les deux derniers se passent d'un toucher (« Un peu de tout », « Pareil »).
///
/// Il remplace les deux questions et les quatre comparaisons (lot 1,
/// octobre 2026). L'écran des styles ne montre que ceux de la galerie, illustrés
/// par trois de ses affiches : on reconnaît ses propres films d'un coup d'œil,
/// sans lire un mot de plus. L'écran des films de départ montre six films de la
/// galerie dans ce style, variés, les coups de cœur d'abord.
///
/// Il porte aussi la question de « Un film comme… » : ce qu'on veut retrouver
/// du film cherché, en une ou plusieurs réponses.
///
/// C'est une page plate, comme les écrans de réglage, et elle porte aussi
/// l'attente des cinq et ses échecs : on ne change de décor qu'une fois les
/// cinq arrivés.
struct CineMatchStartView: View {
    let viewModel: CineMatchViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// « Un autre style » a été touché : les styles restants s'affichent sous
    /// les six.
    @State private var showsOtherStyles = false
    /// Le film touché (de départ ou second). Il s'allume avant qu'on parte,
    /// pour qu'il soit vu comme pris : sans ce temps, la page change sous le
    /// doigt.
    @State private var pressedFilmID: Int?
    /// La retouche touchée, `nil` dans la clé pour « Pareil ».
    @State private var pressedTweak: String?
    /// « Ce soir », ouvert quand rien n'a été trouvé.
    @State private var showsSituation = false

    private var isSeries: Bool { viewModel.format == .series }
    @Environment(\.horizontalSizeClass) private var widthClass
    /// Les pages d'affiches prennent une largeur où les trois colonnes gardent
    /// des affiches de main ; les listes de réponses restent plus étroites.
    private var pageWidth: CGFloat { viewModel.step == .tweak || viewModel.step == .recall ? Wide.reading : 720 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            page
                .id(pageKey)
                .transition(.opacity)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .wideColumn(pageWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PlanGround(tone: .cineMatch))
        .animation(.easeOut(duration: 0.2), value: pageKey)
        .cineMatchSituationRetry(viewModel, isPresented: $showsSituation)
        .onChange(of: viewModel.step) { _, _ in
            pressedFilmID = nil
            pressedTweak = nil
        }
        .onChange(of: viewModel.format) { _, _ in
            showsOtherStyles = false
        }
    }

    /// Ce qui fait changer de page : chaque écran, et l'arrivée des styles.
    private var pageKey: String {
        let failed = viewModel.errorMessage != nil
        switch viewModel.step {
        case .style: return "style-\(viewModel.styleTiles.isEmpty)-\(failed)"
        case .anchor: return "anchor-\(failed)"
        case .refine: return "refine-\(failed)"
        case .tweak: return "tweak-\(failed)"
        case .recall: return "recall"
        default: return "\(viewModel.step)-\(failed)"
        }
    }

    // MARK: - L'en-tête

    private var header: some View {
        CineMatchPageHeader(backTitle: backTitle, onBack: { viewModel.goBack() }) {
            if let number = questionNumber {
                // Les quatre questions sont annoncées : on sait où l'on en est,
                // et qu'il n'y en aura pas d'autre. Pas d'animation : le chiffre
                // change avec la page, qui a déjà la sienne.
                Text(String(localized: "Question \(number) sur 4", bundle: .app))
                    .planFont(12)
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink3)
            }
        }
    }

    /// La question affichée, de 1 à 4. Un écran que le serveur saute (pas de
    /// retouche possible) garde la numérotation des autres : la quatrième
    /// n'apparaît simplement pas.
    private var questionNumber: Int? {
        guard viewModel.errorMessage == nil else { return nil }
        switch viewModel.step {
        case .style: return 1
        case .anchor: return 2
        case .refine: return 3
        case .tweak: return 4
        default: return nil
        }
    }

    /// Ce que la question attend, en une action : sous chaque titre, au même
    /// endroit, dans le même ton.
    private func actionLine(_ text: String) -> some View {
        CineMatchActionLine(text: text)
    }

    /// Des styles, on ressort ; plus loin, on revient d'un pas.
    private var backTitle: String {
        viewModel.step == .style
            ? String(localized: "Annuler", bundle: .app)
            : String(localized: "Retour", bundle: .app)
    }

    // MARK: - Les pages

    @ViewBuilder
    private var page: some View {
        if let message = viewModel.errorMessage {
            failure(message)
        } else {
            switch viewModel.step {
            case .style where viewModel.styleTiles.isEmpty && viewModel.isLoadingStyles:
                CinechillSpinner(size: 26)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel(String(localized: "Chargement…", bundle: .app))
            case .style where viewModel.styleTiles.isEmpty:
                // Le serveur rend toujours ses dix styles ; une réponse vide
                // ne laisse pas l'écran sans issue pour autant.
                PlanEmptyState(
                    title: String(localized: "Aucun style à proposer", bundle: .app),
                    message: isSeries
                        ? String(localized: "On peut quand même te proposer cinq séries.", bundle: .app)
                        : String(localized: "On peut quand même te proposer cinq films.", bundle: .app),
                    actionTitle: String(localized: "Peu importe, propose-moi", bundle: .app),
                    action: { Task { await viewModel.chooseAnyStyle() } }
                )
                .frame(maxHeight: .infinity)
            case .style:
                stylesPage
            case .anchor:
                anchorPage
            case .refine:
                refinePage
            case .tweak:
                tweakPage
            case .recall:
                recallPage
            case .loadingFive:
                waiting
            default:
                Color.clear
            }
        }
    }

    private func questionTitle(_ text: String) -> some View {
        CineMatchQuestionTitle(text: text)
    }

    // MARK: Les styles

    /// Deux colonnes de tuiles ; une seule quand le texte est agrandi au point
    /// que « Science-fiction et fantastique » ne tiendrait plus en deux lignes.
    private var styleColumns: Int { typeSize.isAccessibilitySize ? 1 : 2 }

    private var stylesPage: some View {
        let others = viewModel.otherStyles

        return ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    questionTitle(String(localized: "Tu as envie de quoi ce soir ?", bundle: .app))
                    actionLine(String(localized: "Choisis un genre.", bundle: .app))

                    styleGrid(viewModel.mainStyles)
                        .padding(.top, 18)

                    if showsOtherStyles, !others.isEmpty {
                        styleGrid(others)
                            .padding(.top, Metrics.gutter)
                            .id("others")
                            .transition(.opacity)
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    textLink(String(localized: "Peu importe, propose-moi", bundle: .app), tint: Ink.ink) {
                        Task { await viewModel.chooseAnyStyle() }
                    }
                    .disabled(viewModel.pendingStyle != nil)

                    if !showsOtherStyles, !others.isEmpty {
                        textLink(String(localized: "Un autre style", bundle: .app), tint: Ink.ink2) {
                            withAnimation(.easeOut(duration: 0.2)) { showsOtherStyles = true }
                            // Les styles ajoutés tombent sous les six : sans ce
                            // défilement, rien ne disait qu'ils étaient arrivés.
                            Task {
                                try? await Task.sleep(for: .milliseconds(60))
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                                    reader.scrollTo("others", anchor: .top)
                                }
                            }
                        }
                        .disabled(viewModel.pendingStyle != nil)
                    }
                }
                .padding(.top, 6)
                .background(CineMatchInk.ground)
            }
        }
        .onAppear { prefetchTilePosters() }
        .onChange(of: viewModel.styleTiles) { _, _ in prefetchTilePosters() }
    }

    private func prefetchTilePosters() {
        PosterImageCache.shared.prefetch(viewModel.styleTiles.flatMap(\.films).map(\.thumbURL))
    }

    /// Une grille et non une pile de rangées : chaque rangée prend la hauteur
    /// de sa tuile la plus haute, et ses voisines s'étirent jusqu'à elle.
    private func styleGrid(_ tiles: [CineMatchStyleTile]) -> some View {
        let columns = styleColumns
        let rows = stride(from: 0, to: tiles.count, by: columns).map {
            Array(tiles[$0 ..< min($0 + columns, tiles.count)])
        }

        return Grid(horizontalSpacing: Metrics.gutter, verticalSpacing: Metrics.gutter) {
            ForEach(rows, id: \.first?.style) { row in
                GridRow {
                    ForEach(row) { tile in
                        styleTile(tile)
                    }
                    // Une tuile seule sur la dernière rangée garde sa largeur
                    // d'une colonne.
                    ForEach(0 ..< (columns - row.count), id: \.self) { _ in
                        Color.clear.gridCellUnsizedAxes(.vertical)
                    }
                }
            }
        }
    }

    private func styleTile(_ tile: CineMatchStyleTile) -> some View {
        let isPending = viewModel.pendingStyle == tile.style
        let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)

        return Button {
            Task { await viewModel.chooseStyle(tile.style) }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Text(tile.style.title)
                    .planFont(14, weight: .semibold)
                    .foregroundStyle(Ink.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 0)

                // Les films du style arrivent : la tuile prise le dit au lieu
                // de rester figée sous le doigt. Le projecteur se pose sur les
                // affiches et non à côté du nom, qu'il aurait fait passer à la
                // ligne au moment du toucher.
                Group {
                    if tile.films.isEmpty {
                        Text(isSeries
                             ? String(localized: "Aucune série de ta galerie", bundle: .app)
                             : String(localized: "Aucun film de ta galerie", bundle: .app))
                            .planFont(11.5)
                            .foregroundStyle(Ink.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        StyleTilePosters(films: tile.films)
                    }
                }
                .opacity(isPending ? 0.3 : 1)
                .overlay {
                    if isPending {
                        CinechillSpinner(size: 16)
                            .frame(width: 16, height: 16)
                            .transition(.opacity)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(CineMatchInk.ground2, in: shape)
            .overlay(shape.strokeBorder(isPending ? Ink.ink : Ink.ruleSet, lineWidth: 1))
            .contentShape(shape)
            .animation(.easeOut(duration: 0.12), value: isPending)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
        .disabled(viewModel.pendingStyle != nil && !isPending)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tile.style.title)
        .accessibilityValue(
            isPending
                ? String(localized: "Chargement…", bundle: .app)
                : tile.films.map(\.title).joined(separator: ", ")
        )
        .accessibilityAddTraits(.isButton)
    }

    private func textLink(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .planFont(14, weight: .medium)
                .foregroundStyle(tint)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .frame(minHeight: Metrics.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
    }

    // MARK: Les films de départ

    /// Trois colonnes d'affiches ; deux quand le texte est agrandi, pour que
    /// les titres restent lisibles sous elles.
    private var anchorColumns: Int { typeSize.isAccessibilitySize ? 2 : 3 }

    @ViewBuilder
    private var anchorPage: some View {
        if let starters = viewModel.starterPage, !starters.films.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    questionTitle(isSeries
                        ? String(localized: "Une série proche de… ?", bundle: .app)
                        : String(localized: "Un film proche de… ?", bundle: .app))
                    actionLine(String(localized: "Choisis le plus proche de ton envie.", bundle: .app))

                    Text(starters.style.title)
                        .planLabel()
                        .foregroundStyle(Ink.ink2)
                        .padding(.top, 10)

                    posterGrid(starters.films, from: .anchor) { film in
                        await viewModel.chooseAnchor(film)
                    }
                        .id(starters.page)
                        .transition(.opacity)
                        .padding(.top, 16)
                        .opacity(viewModel.isLoadingStarters ? 0.4 : 1)
                }
                .padding(.bottom, 12)
                .animation(.easeOut(duration: 0.2), value: starters.page)
                .animation(.easeOut(duration: 0.15), value: viewModel.isLoadingStarters)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Un style qui tient sur une page n'a pas d'autres films : le
                // lien ramènerait les mêmes.
                if starters.hasMore {
                    Button {
                        Task { await viewModel.moreStarters() }
                    } label: {
                        Group {
                            if viewModel.isLoadingStarters {
                                CinechillSpinner(size: 16)
                                    .frame(width: 16, height: 16)
                            } else {
                                Text("Pas ceux-là", bundle: .app)
                                    .planFont(14, weight: .medium)
                                    .foregroundStyle(Ink.ink)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: Metrics.control)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableScaleStyle(scale: 0.97))
                    .disabled(viewModel.isLoadingStarters || pressedFilmID != nil)
                    .accessibilityLabel(
                        viewModel.isLoadingStarters
                            ? String(localized: "Chargement…", bundle: .app)
                            : String(localized: "Pas ceux-là", bundle: .app)
                    )
                    .padding(.top, 6)
                    .background(CineMatchInk.ground)
                }
            }
            .onAppear { prefetchStarterPosters() }
            .onChange(of: starters.page) { _, _ in prefetchStarterPosters() }
        } else {
            PlanEmptyState(
                title: isSeries
                    ? String(localized: "Aucune série dans ce style", bundle: .app)
                    : String(localized: "Aucun film dans ce style", bundle: .app),
                message: String(localized: "Choisis un autre style, ou touche « Peu importe, propose-moi ».", bundle: .app),
                actionTitle: String(localized: "Choisir un autre style", bundle: .app),
                action: { viewModel.goBack() }
            )
            .frame(maxHeight: .infinity)
        }
    }

    private func prefetchStarterPosters() {
        PosterImageCache.shared.prefetch(
            (viewModel.starterPage?.films ?? []).map { $0.posterURL(isWide: typeSize.isAccessibilitySize) }
        )
    }

    /// La grille d'affiches des films de départ et des seconds films. `step`
    /// est l'écran qu'elle sert : si le modèle n'en part pas, le geste a été
    /// refusé et l'affiche touchée ne reste pas prise.
    private func posterGrid(
        _ films: [CineMatchGalleryFilm],
        from step: CineMatchViewModel.Step,
        choose: @escaping (CineMatchGalleryFilm) async -> Void
    ) -> some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: Metrics.gutter, alignment: .top),
            count: anchorColumns
        )
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            ForEach(films) { film in
                posterTile(film, from: step, choose: choose)
            }
        }
        // Le cadre de l'affiche prise déborde de 4 pt : sans cette marge, la
        // vue défilante le rognait sur les bords (retour de Pierre, 13 oct.).
        .padding(6)
    }

    private func posterTile(
        _ film: CineMatchGalleryFilm,
        from step: CineMatchViewModel.Step,
        choose: @escaping (CineMatchGalleryFilm) async -> Void
    ) -> some View {
        // Les voisins du film de départ arrivent : l'affiche prise le dit,
        // après « Réessayer » aussi.
        let isWaiting = viewModel.isLoadingNear && viewModel.anchor?.id == film.id
        let isPressed = pressedFilmID == film.id || isWaiting

        return CineMatchPosterTile(film: film, isPressed: isPressed, isWaiting: isWaiting) {
            guard pressedFilmID == nil, !viewModel.isLoadingStarters, !viewModel.isLoadingNear else { return }
            pressedFilmID = film.id
            Task {
                // Le temps de voir l'affiche prise, puis on part.
                try? await Task.sleep(for: .milliseconds(150))
                await choose(film)
                // Le modèle a refusé le geste : l'affiche ne reste pas prise.
                if viewModel.step == step { pressedFilmID = nil }
            }
        }
        .disabled((pressedFilmID != nil || viewModel.isLoadingNear) && !isPressed)
    }

    // MARK: Le second film

    /// « Plutôt du côté de… ? » : six films de la galerie proches du film de
    /// départ, qui tirent chacun dans une direction. « Pile comme Heat » passe
    /// l'écran.
    @ViewBuilder
    private var refinePage: some View {
        if let anchor = viewModel.anchor, let near = viewModel.nearPage, near.asksFacets {
            facetPage(near.facets, anchor: anchor)
        } else if let anchor = viewModel.anchor, let near = viewModel.nearPage {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    questionTitle(String(localized: "Plutôt du côté de… ?", bundle: .app))
                    actionLine(isSeries
                        ? String(localized: "Choisis une seconde série, ou garde \(anchor.title) seule.", bundle: .app)
                        : String(localized: "Choisis un second film, ou garde \(anchor.title) seul.", bundle: .app))

                    posterGrid(near.films, from: .refine) { film in
                        await viewModel.chooseSecond(film)
                    }
                    .padding(.top, 16)
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                textLink(String(localized: "Pile comme \(anchor.title)", bundle: .app), tint: Ink.ink) {
                    Task { await viewModel.skipSecond() }
                }
                .disabled(pressedFilmID != nil)
                .padding(.top, 6)
                .background(CineMatchInk.ground)
            }
            .onAppear {
                PosterImageCache.shared.prefetch(near.films.map { $0.posterURL(isWide: typeSize.isAccessibilitySize) })
            }
        }
    }

    // MARK: Les facettes

    /// « Tu veux retrouver quoi de Heat ? » : ce que les cinq doivent avoir
    /// en commun avec le film de départ, dit avec des mots qui valent pour
    /// d'autres films.
    /// « Un peu de tout » garde le film entier.
    private func facetPage(_ facets: [CineMatchFacet], anchor: CineMatchGalleryFilm) -> some View {
        answersPage(
            anchor: anchor, facets: facets, chosen: viewModel.chosenFacets,
            confirmTitle: String(localized: "Continuer", bundle: .app),
            toggle: viewModel.toggleFacet,
            confirm: viewModel.confirmFacets,
            skip: viewModel.skipFacets
        )
    }

    // MARK: La question de « Un film comme… »

    /// La même question, sur un film trouvé par recherche. « Un peu de tout »
    /// la passe, même avant qu'elle arrive.
    @ViewBuilder
    private var recallPage: some View {
        if let anchor = viewModel.anchor {
            answersPage(
                anchor: anchor, facets: viewModel.recallFacets, chosen: viewModel.recalledFacets,
                isLoading: viewModel.isLoadingRecall, hasFailed: viewModel.recallFailed,
                confirmTitle: isSeries
                    ? String(localized: "Voir les séries", bundle: .app)
                    : String(localized: "Voir les films", bundle: .app),
                toggle: viewModel.toggleRecall,
                confirm: viewModel.confirmRecall,
                skip: viewModel.skipRecall
            )
        }
    }

    /// « Tu veux retrouver quoi de Shrek ? » : une ou plusieurs réponses, puis
    /// le bouton. Les deux parcours posent la même question ; l'un n'acceptait
    /// qu'une réponse.
    private func answersPage(
        anchor: CineMatchGalleryFilm, facets: [CineMatchFacet], chosen: [CineMatchFacet],
        isLoading: Bool = false, hasFailed: Bool = false, confirmTitle: String,
        toggle: @escaping (CineMatchFacet) -> Void,
        confirm: @escaping () async -> Void,
        skip: @escaping () async -> Void
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                questionTitle(String(localized: "Tu veux retrouver quoi de \(anchor.title) ?", bundle: .app))
                if !hasFailed {
                    actionLine(String(localized: "Choisis une ou plusieurs réponses.", bundle: .app))
                }

                if isLoading {
                    CinechillSpinner(size: 26)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 72)
                        .accessibilityLabel(String(localized: "Chargement…", bundle: .app))
                } else if hasFailed {
                    recallFailure
                        .padding(.top, 18)
                } else {
                    VStack(spacing: 7) {
                        ForEach(facets) { facet in
                            choiceRow(
                                title: facet.label, detail: nil,
                                isOn: chosen.contains(facet),
                                isLocked: false, showsCheck: true
                            ) {
                                toggle(facet)
                            }
                        }
                    }
                    .padding(.top, 18)
                    .transition(.opacity)
                }
            }
            .padding(.bottom, 12)
            .animation(.easeOut(duration: 0.2), value: isLoading)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if !hasFailed {
                    PlanButton(title: confirmTitle, isEnabled: !chosen.isEmpty) {
                        Task { await confirm() }
                    }
                }
                textLink(String(localized: "Un peu de tout", bundle: .app), tint: Ink.ink) {
                    Task { await skip() }
                }
            }
            .padding(.top, 10)
            .background(CineMatchInk.ground)
        }
    }

    /// Une coupure faisait sauter la question sans un mot.
    private var recallFailure: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(isSeries
                 ? String(localized: "On n'a pas pu charger les réponses. Réessaie, ou touche « Un peu de tout » pour voir les séries sans répondre.", bundle: .app)
                 : String(localized: "On n'a pas pu charger les réponses. Réessaie, ou touche « Un peu de tout » pour voir les films sans répondre.", bundle: .app))
                .planFont(13.5)
                .foregroundStyle(Ink.ink2)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await viewModel.retryRecall() }
            } label: {
                Text("Réessayer", bundle: .app)
                    .planFont(14, weight: .semibold)
                    .foregroundStyle(Ink.ink)
                    .padding(.trailing, 18)
                    .frame(minHeight: Metrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle(scale: 0.97))
        }
    }

    // MARK: La retouche

    /// « Comme Heat, mais… ? » : ce qu'on change au film de départ. Chaque
    /// réponse dit ce qu'elle fait, et seules celles qui ont un sens pour ce
    /// film sont là. « Pareil » passe l'écran.
    @ViewBuilder
    private var tweakPage: some View {
        if let anchor = viewModel.anchor, let near = viewModel.nearPage {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    questionTitle(String(localized: "Comme \(anchor.title), mais… ?", bundle: .app))
                    actionLine(String(localized: "Choisis ce qui doit changer.", bundle: .app))

                    if !viewModel.chosenFacets.isEmpty {
                        let asked = viewModel.chosenFacets.map(\.label.afterColon).joined(separator: ", ")
                        Text(String(localized: "Proche de \(anchor.title) : \(asked)", bundle: .app))
                            .planFont(12.5)
                            .foregroundStyle(Ink.ink2)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 6)
                    } else if let second = viewModel.secondFilm {
                        Text(String(localized: "Proche de \(anchor.title) et \(second.title)", bundle: .app))
                            .planFont(12.5)
                            .foregroundStyle(Ink.ink2)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 6)
                    }

                    VStack(spacing: 7) {
                        tweakRow(nil, anchor: anchor)
                        ForEach(near.tweaks, id: \.self) { tweak in
                            tweakRow(tweak, anchor: anchor)
                        }
                    }
                    .padding(.top, 18)
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func tweakRow(_ tweak: CineMatchTweak?, anchor: CineMatchGalleryFilm) -> some View {
        let key = tweak?.rawValue ?? "same"
        return choiceRow(
            title: tweak?.title(series: isSeries) ?? String(localized: "Pareil", bundle: .app),
            detail: tweakConsequence(tweak, anchor: anchor),
            isOn: pressedTweak == key,
            isLocked: pressedTweak != nil
        ) {
            guard pressedTweak == nil else { return }
            pressedTweak = key
            Task {
                // La ligne s'allume, puis on part : la réponse est vue prise.
                try? await Task.sleep(for: .milliseconds(150))
                await viewModel.chooseTweak(tweak)
                if viewModel.step == .tweak { pressedTweak = nil }
            }
        }
    }

    /// Une réponse en ligne : son titre, et ce qu'elle fait s'il faut le dire.
    /// Touchée, elle s'allume ; les autres se figent le temps qu'on parte.
    /// `showsCheck` : plusieurs réponses possibles. La case vide le dit avant
    /// le premier toucher.
    private func choiceRow(title: String, detail: String?, isOn: Bool, isLocked: Bool,
                           showsCheck: Bool = false,
                           action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
        return Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .planFont(15, weight: .medium)
                        .foregroundStyle(isOn ? CineMatchInk.ground : Ink.ink)
                    if let detail {
                        Text(detail)
                            .planFont(12)
                            .foregroundStyle(isOn ? CineMatchInk.ground.opacity(0.62) : Ink.ink2)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                if showsCheck {
                    Image(systemName: isOn ? "checkmark.square.fill" : "square")
                        .planFont(17)
                        .foregroundStyle(isOn ? CineMatchInk.ground : Ink.ink3)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .background(isOn ? Ink.ink : CineMatchInk.ground2, in: shape)
            .overlay(shape.strokeBorder(isOn ? Ink.ink : Ink.ruleSet, lineWidth: 1))
            .contentShape(shape)
            .animation(.easeOut(duration: 0.12), value: isOn)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.985))
        .disabled(isLocked && !isOn)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    /// Ce que fait la réponse, dit avec le film de départ : « Sortis à partir
    /// de 2000 » plutôt que « plus récents ».
    private func tweakConsequence(_ tweak: CineMatchTweak?, anchor: CineMatchGalleryFilm) -> String {
        switch tweak {
        case nil:
            return String(localized: "Au plus près de \(anchor.title)", bundle: .app)
        case .recent:
            guard let year = anchor.releaseDate.flatMap({ Int($0.prefix(4)) }) else {
                return isSeries
                    ? String(localized: "Des séries plus récentes", bundle: .app)
                    : String(localized: "Des films plus récents", bundle: .app)
            }
            // La décennie suivante : c'est ce que le serveur exige. En texte,
            // pour qu'une année ne prenne pas d'espace de milliers.
            let from = String(year / 10 * 10 + 10)
            return isSeries
                ? String(localized: "Sorties à partir de \(from)", bundle: .app)
                : String(localized: "Sortis à partir de \(from)", bundle: .app)
        case .lesser:
            return isSeries
                ? String(localized: "Des séries moins vues que \(anchor.title)", bundle: .app)
                : String(localized: "Des films moins vus que \(anchor.title)", bundle: .app)
        case .lighter:
            return String(localized: "Avec plus d'humour ou de douceur", bundle: .app)
        case .darker:
            return String(localized: "Avec plus de tension ou de noirceur", bundle: .app)
        }
    }

    // MARK: L'attente et l'échec

    /// L'attente des cinq : le projecteur tourne, et une phrase dit ce qui se
    /// passe, en nommant le film de départ. Rien qui prétende une durée.
    private var waiting: some View {
        VStack(spacing: 14) {
            CinechillSpinner(size: 28)
            Text(waitingText)
                .planFont(13.5)
                .foregroundStyle(Ink.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var waitingText: String {
        switch (viewModel.anchor, isSeries) {
        case (let anchor?, false):
            String(localized: "On cherche des films proches de \(anchor.title)…", bundle: .app)
        case (let anchor?, true):
            String(localized: "On cherche des séries proches de \(anchor.title)…", bundle: .app)
        case (nil, false):
            String(localized: "On cherche tes cinq films…", bundle: .app)
        case (nil, true):
            String(localized: "On cherche tes cinq séries…", bundle: .app)
        }
    }

    /// Aucun film pour cette soirée : rien n'a échoué, et « Réessayer » ne
    /// changerait rien. On ouvre « Ce soir » sur place : les réponses restent,
    /// et la recherche repart avec le nouveau réglage.
    @ViewBuilder
    private func failure(_ message: String) -> some View {
        if viewModel.failureIsNoCandidates {
            PlanEmptyState(
                title: isSeries
                    ? String(localized: "Aucune série pour ce soir", bundle: .app)
                    : String(localized: "Aucun film pour ce soir", bundle: .app),
                message: message,
                actionTitle: String(localized: "Modifier la soirée", bundle: .app),
                action: { showsSituation = true },
                secondaryTitle: String(localized: "Retour à l'accueil", bundle: .app),
                secondaryAction: { viewModel.backToHome() }
            )
            .frame(maxHeight: .infinity)
        } else {
            PlanEmptyState(
                title: isSeries
                    ? String(localized: "Impossible de charger les séries", bundle: .app)
                    : String(localized: "Impossible de charger les films", bundle: .app),
                message: message,
                actionTitle: String(localized: "Réessayer", bundle: .app),
                action: { Task { await viewModel.retry() } },
                secondaryTitle: String(localized: "Retour à l'accueil", bundle: .app),
                secondaryAction: { viewModel.backToHome() }
            )
            .frame(maxHeight: .infinity)
        }
    }
}

// MARK: - Les éléments communs aux pages

/// L'en-tête d'une page du parcours : la sortie à gauche, rien d'autre ou le
/// numéro de la question à droite.
struct CineMatchPageHeader<Trailing: View>: View {
    let backTitle: String
    let onBack: () -> Void
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                Text(backTitle)
                    .planFont(13, weight: .medium)
                    .foregroundStyle(Ink.ink2)
                    .padding(.trailing, 12)
                    .frame(minHeight: Metrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle(scale: 0.96))

            Spacer(minLength: 0)

            trailing()
        }
        .frame(minHeight: 34)
    }
}

struct CineMatchQuestionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .planFont(24, weight: .regular, design: .serif)
            .kerning(0.1)
            .lineSpacing(2)
            .foregroundStyle(Ink.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 14)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Ce que la page attend, en une action, sous son titre.
struct CineMatchActionLine: View {
    let text: String

    var body: some View {
        Text(text)
            .planFont(12.5)
            .foregroundStyle(Ink.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
    }
}

/// Une affiche qu'on touche pour la prendre : elle s'allume, puis on part.
struct CineMatchPosterTile: View {
    let film: CineMatchGalleryFilm
    let isPressed: Bool
    var isWaiting = false
    let action: () -> Void

    /// La hauteur du titre sous l'affiche suit la taille du texte : à 30 pt
    /// fixes, deux lignes agrandies étaient coupées à mi-hauteur.
    @ScaledMetric(relativeTo: .caption) private var captionHeight: CGFloat = 30
    /// Au texte agrandi, les grilles passent à deux colonnes.
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                PosterImageView(url: film.posterURL(isWide: typeSize.isAccessibilitySize), contentMode: .fill)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Ink.ink.opacity(0.18), lineWidth: 1))
                    // Le cadre de l'affiche prise, décollé d'elle comme sur la
                    // maquette, et le point « acquis ».
                    .overlay {
                        if isPressed {
                            shape
                                .strokeBorder(Ink.ink, lineWidth: 1.5)
                                .padding(-4)
                                .transition(.opacity)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isPressed {
                            PlanLight()
                                .padding(6)
                        }
                    }
                    .overlay {
                        if isWaiting {
                            CinechillSpinner(size: 18)
                                .frame(width: 34, height: 34)
                                .background(CineMatchInk.ground.opacity(0.8), in: Circle())
                                .transition(.opacity)
                        }
                    }

                Text(film.title)
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: captionHeight, alignment: .topLeading)
            }
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.12), value: isPressed)
            .animation(.easeOut(duration: 0.15), value: isWaiting)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
        .accessibilityLabel(film.title)
        .accessibilityValue(isWaiting ? String(localized: "Chargement…", bundle: .app) : "")
        .accessibilityAddTraits(isPressed ? [.isSelected] : [])
    }
}

// MARK: - Les affiches d'une tuile

/// Trois affiches de la galerie, côte à côte, sans titre : on reconnaît ses
/// propres films sans les lire. Une case reste vide, au trait, quand le style
/// en compte moins de trois : la rangée garde sa hauteur.
private struct StyleTilePosters: View {
    let films: [CineMatchGalleryFilm]

    private static let slots = 3

    /// Sur une colonne, au texte agrandi, la tuile prend toute la largeur :
    /// les affiches ne la suivent pas au-delà de cette mesure.
    private static let maxWidth: CGFloat = 180

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0 ..< Self.slots, id: \.self) { slot in
                let shape = RoundedRectangle(cornerRadius: 2, style: .continuous)
                Group {
                    if slot < films.count {
                        PosterImageView(url: films[slot].thumbURL, contentMode: .fill)
                            .clipShape(shape)
                            .overlay(shape.strokeBorder(Ink.ink.opacity(0.18), lineWidth: 1))
                    } else {
                        shape.strokeBorder(Ink.rule, lineWidth: 1)
                    }
                }
                .aspectRatio(2 / 3, contentMode: .fit)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: Self.maxWidth, alignment: .leading)
        .accessibilityHidden(true)
    }
}

// MARK: - Les retouches

extension CineMatchTweak {
    /// Le nom de la réponse, accordé au film ou à la série.
    func title(series: Bool) -> String {
        switch (self, series) {
        case (.recent, false): String(localized: "Plus récent", bundle: .app)
        case (.recent, true): String(localized: "Plus récente", bundle: .app)
        case (.lesser, false): String(localized: "Moins connu", bundle: .app)
        case (.lesser, true): String(localized: "Moins connue", bundle: .app)
        case (.lighter, false): String(localized: "Plus léger", bundle: .app)
        case (.lighter, true): String(localized: "Plus légère", bundle: .app)
        case (.darker, _): String(localized: "Plus sombre", bundle: .app)
        }
    }

    /// La même, en fin de la ligne des cinq : « Un film proche de Heat,
    /// plus récent ».
    func suffix(series: Bool) -> String {
        switch (self, series) {
        case (.recent, false): String(localized: "plus récent", bundle: .app)
        case (.recent, true): String(localized: "plus récente", bundle: .app)
        case (.lesser, false): String(localized: "moins connu", bundle: .app)
        case (.lesser, true): String(localized: "moins connue", bundle: .app)
        case (.lighter, false): String(localized: "plus léger", bundle: .app)
        case (.lighter, true): String(localized: "plus légère", bundle: .app)
        case (.darker, _): String(localized: "plus sombre", bundle: .app)
        }
    }
}

// MARK: - Les noms des styles

// Une propriété calculée et non une table statique : la langue peut changer
// en cours de route, et une chaîne résolue une fois ne suivrait pas.

extension CineMatchStyle {
    var title: String {
        switch self {
        case .thriller: String(localized: "Thriller", bundle: .app)
        case .action: String(localized: "Action et aventure", bundle: .app)
        case .scifi: String(localized: "Science-fiction et fantastique", bundle: .app)
        case .comedy: String(localized: "Comédies", bundle: .app)
        case .drama: String(localized: "Drames", bundle: .app)
        case .romance: String(localized: "Romances", bundle: .app)
        case .horror: String(localized: "Horreur", bundle: .app)
        case .animation: String(localized: "Animation et famille", bundle: .app)
        case .history: String(localized: "Guerre et histoire", bundle: .app)
        case .documentary: String(localized: "Documentaires", bundle: .app)
        }
    }
}
