import SwiftUI

/// L'accueil — l'écran de découverte.
///
/// Cinq rangées, chacune avec une intention distincte et un titre qui dit
/// exactement ce qu'elle contient. Le contenu périssable — ce qui est en salle
/// — passe en tête ; la navigation permanente descend. Cet ordre était juste et
/// n'a pas bougé.
///
/// Ce qui a changé : les titres passent à l'échelle de titre de l'application,
/// les pastilles vert/bleu deviennent le point de lumière, le filtre des
/// plateformes cesse d'être un carré gris à curseurs pour devenir une ligne qui
/// **montre ce qu'elle filtre**, et la vignette d'affiche est désormais celle
/// que toute l'app partage.
struct HomeView: View {
    /// Les deux lignes de titre réservées sous l'affiche, qui grandissent
    /// avec le texte (Dynamic Type) pour que les rangées restent alignées.
    @ScaledMetric(relativeTo: .caption2) private var titleHeight = PosterCell.titleHeight
    private var posterTitleHeight: CGFloat { widthClass.isWide ? titleHeight * Wide.type : titleHeight }
    @Environment(\.horizontalSizeClass) private var widthClass
    /// La largeur d'une affiche dans une rangée.
    private var railWidth: CGFloat { widthClass.isWide ? Wide.rail : 104 }
    /// La hauteur d'une carte « Parcourir », qui suit celle de son titre.
    @ScaledMetric(relativeTo: .footnote) private var browseRow: CGFloat = 84
    @Bindable var homeModel: HomeViewModel
    @EnvironmentObject private var libraryStore: LibraryStore
    @EnvironmentObject private var profileStore: UserProfileStore
    @EnvironmentObject private var socialStore: SocialStore
    @Environment(BadgesViewModel.self) private var badgesModel
    @Environment(MediaCatalog.self) private var catalog
    @EnvironmentObject private var authService: AuthService
    @Environment(\.isSelectedTab) private var isSelectedTab
    @Environment(\.scenePhase) private var scenePhase

    @State private var region = WatchRegionStore.shared
    @State private var showPlatformSheet = false
    @State private var showProfile = false
    /// Le temps d'un « Réessayer » : `loadAll` efface l'erreur dès son départ,
    /// et le bandeau disparaissait sans que rien ne dise qu'on cherchait.
    @State private var isRetrying = false
    @State private var openedProfile: PublicProfile?

    private func reload() async {
        async let rows: Void = homeModel.loadAll(
            preferredPlatformIDs: libraryStore.preferredPlatformIDs, force: true
        )
        async let people: Void = socialStore.loadFollowSuggestions(force: true)
        _ = await (rows, people)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PlanGround().ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: HomeRhythm.section) {
                        // La conséquence, pas le mécanisme : le code HTTP du serveur
                        // ne dit rien à personne. Et une issue, sans quoi il
                        // fallait tuer l'app pour réessayer.
                        if homeModel.errorMessage != nil || isRetrying {
                            HStack(alignment: .firstTextBaseline, spacing: 11) {
                                PlanLight(tint: Ink.warn)
                                Text("Impossible de charger l'accueil. Vérifie ta connexion.", bundle: .app)
                                    .planFont(13)
                                    .foregroundStyle(Ink.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                if isRetrying {
                                    CinechillSpinner(size: 14)
                                        .frame(minHeight: 44)
                                        .accessibilityLabel(String(localized: "Chargement…", bundle: .app))
                                } else {
                                    Button {
                                        Task {
                                            isRetrying = true
                                            await reload()
                                            isRetrying = false
                                        }
                                    } label: {
                                        Text("Réessayer", bundle: .app)
                                            .planLabel()
                                            .foregroundStyle(Ink.ink)
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(PressableScaleStyle())
                                }
                            }
                        }

                        if !homeModel.hasLoadedOnce {
                            loadingState
                        } else {
                            inTheatersSection
                            hallSection
                            // En tête tant qu'on suit peu de monde, ou que
                            // quelqu'un nous suit sans retour ; sinon après
                            // « Populaire ». Décidé au chargement.
                            if socialStore.followSuggestionsLeadHome {
                                followSuggestionsSection
                            }
                            becauseYouWatchedSection
                            trendingSection
                            popularSection
                            if !socialStore.followSuggestionsLeadHome {
                                followSuggestionsSection
                            }
                            if !homeModel.browseCategories.isEmpty {
                                browseSection
                            }
                        }
                    }
                    .padding(.horizontal, Metrics.margin)
                    .padding(.top, 20)
                    .padding(.bottom, 20)
                    .foldsTabBar()
                }
                .scrollIndicators(.hidden)
                .refreshable { await reload() }
            }
            .safeAreaInset(edge: .top) {
                AppHeaderView(title: String(localized: "Accueil", bundle: .app), onProfileTap: { showProfile = true })
            }
            .navigationBarHidden(true)
            .tabRoot()
            .navigationDestination(for: MediaItem.self) { item in
                ItemDetailView(item: item)
            }
            .navigationDestination(for: HomeBrowseCategory.self) { category in
                GenrePopularListView(category: category, homeModel: homeModel)
            }
            .navigationDestination(item: $openedProfile) { profile in
                PublicProfileView(profile: profile)
            }
            .sheet(isPresented: $showPlatformSheet) {
                PlatformPickerSheet()
                    .environmentObject(libraryStore)
                    .environment(catalog)
            }
            .fullScreenCover(isPresented: $showProfile) {
                ProfileView(badgesModel: badgesModel)
                    .environmentObject(profileStore)
                    .environmentObject(libraryStore)
                    .environmentObject(authService)
                    .environmentObject(socialStore)
            }
            .task {
                await catalog.loadIfNeeded()
                // `RootView` a normalement déjà tout demandé pendant l'ouverture ; cet appel
                // ne sert qu'aux cas où le préchargement n'a pas eu lieu ou n'a pas abouti.
                await homeModel.loadAllIfNeeded(preferredPlatformIDs: libraryStore.preferredPlatformIDs)
            }
            .task {
                await socialStore.loadFollowSuggestions()
            }
            // Aussi à la fin du premier chargement : des plateformes arrivées
            // après l'attente de l'ouverture laissaient « Populaire » sans
            // filtre sous la ligne « Mes plateformes ». Une liste déjà filtrée
            // pour ces plateformes ne repart pas.
            .task(id: PopularFilterKey(
                loaded: homeModel.hasLoadedOnce, visible: isSelectedTab, platforms: libraryStore.preferredPlatformIDs
            )) {
                // Changées depuis un autre onglet, elles attendent qu'on revienne ici.
                guard homeModel.hasLoadedOnce, isSelectedTab else { return }
                // Les plateformes se cochent une à une : on attend la dernière
                // plutôt que de recharger la liste à chaque coche.
                try? await Task.sleep(for: .milliseconds(800))
                guard !Task.isCancelled else { return }
                await homeModel.refreshPopular(using: libraryStore.preferredPlatformIDs)
            }
            // Un autre pays : d'autres films en salle, d'autres catalogues.
            .task(id: RegionKey(
                loaded: homeModel.hasLoadedOnce, visible: isSelectedTab, region: region.current
            )) {
                guard homeModel.hasLoadedOnce, isSelectedTab,
                      homeModel.loadedRegion != region.current else { return }
                await catalog.loadIfNeeded()
                await homeModel.loadAll(preferredPlatformIDs: libraryStore.preferredPlatformIDs)
            }
            // L'app reste ouverte des jours : au retour, ce qui date se relit
            // sans que rien ne disparaisse de l'écran.
            .task(id: StaleKey(active: scenePhase == .active, visible: isSelectedTab)) {
                guard scenePhase == .active, isSelectedTab else { return }
                await homeModel.refreshIfStale(preferredPlatformIDs: libraryStore.preferredPlatformIDs)
            }
            .task(id: libraryStore.bannedGenreIDs) {
                homeModel.applyBannedGenres(libraryStore.bannedGenreIDs)
            }
        }
    }

    private var loadingState: some View {
        VStack(spacing: 14) {
            CinechillSpinner(size: 30)
            Text("Chargement…", bundle: .app)
                .planFont(12.5)
                .foregroundStyle(Ink.ink3)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    // MARK: - Au cinéma

    /// Le seul contenu périssable de l'écran, donc le premier. L'ancienneté de
    /// la sortie est affichée : savoir qu'un film va bientôt quitter l'affiche
    /// est ce qui déclenche une décision.
    @ViewBuilder
    private var inTheatersSection: some View {
        if !homeModel.rows.inTheaters.isEmpty {
            VStack(alignment: .leading, spacing: HomeRhythm.title) {
                HomeSectionHeader(title: String(localized: "Au cinéma en ce moment", bundle: .app))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(homeModel.rows.inTheaters) { item in
                            NavigationLink(value: item) {
                                TheaterCardView(
                                    item: item,
                                    inGallery: libraryStore.isInGallery(item),
                                    inWatchlist: libraryStore.isInWatchlist(item)
                                )
                            }
                            .buttonStyle(PressableScaleStyle(scale: 0.96))
                        }
                    }
                    .padding(.horizontal, 1)
                }
                .scrollClipDisabled()
            }
        }
    }

    // MARK: - Le hall of fame

    /// Ce qu'il reste à voir des artistes de son hall. Un titre rangé d'ici
    /// quitte la rangée au retour de sa fiche.
    @ViewBuilder
    private var hallSection: some View {
        let picks = homeModel.rows.hallOfFame.filter {
            !libraryStore.isInGallery($0.item) && !libraryStore.isInWatchlist($0.item)
        }
        if !picks.isEmpty {
            VStack(alignment: .leading, spacing: HomeRhythm.title) {
                HomeSectionHeader(title: String(localized: "De ton hall of fame", bundle: .app))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(picks) { pick in
                            NavigationLink(value: pick.item) {
                                VStack(alignment: .leading, spacing: 0) {
                                    PosterTile(posterPath: pick.item.posterPath, title: pick.item.title, width: railWidth)
                                        .overlay(alignment: .bottomLeading) { seasonPlate(pick.item) }
                                        .padding(.bottom, 7)
                                    Text(verbatim: pick.item.title)
                                        .planFont(12, weight: .medium)
                                        .foregroundStyle(Ink.ink)
                                        .lineLimit(2)
                                    Text(verbatim: pick.artistName)
                                        .planFont(12)
                                        .foregroundStyle(Ink.ink2)
                                        .lineLimit(2)
                                        .padding(.top, 2)
                                }
                                .multilineTextAlignment(.leading)
                                .frame(width: railWidth, alignment: .leading)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text(verbatim: "\(posterAccessibilityLabel(pick.item)), \(pick.artistName)"))
                            }
                            .buttonStyle(PressableScaleStyle(scale: 0.95))
                        }
                    }
                    .padding(.horizontal, 1)
                }
                .scrollClipDisabled()
            }
        }
    }

    // MARK: - Profils à suivre

    @ViewBuilder
    private var followSuggestionsSection: some View {
        if socialStore.followSuggestionsOnHome, !socialStore.followSuggestions.isEmpty {
            FollowSuggestionsSection(onOpen: { openedProfile = $0 })
                .transition(.opacity)
        }
    }

    // MARK: - Parce que vous avez vu…

    /// Le titre nomme le film qui a semé la rangée : la recommandation
    /// s'explique d'elle-même au lieu de tomber du ciel.
    @ViewBuilder
    private var becauseYouWatchedSection: some View {
        if let seeded = homeModel.rows.becauseYouWatched, !seeded.items.isEmpty {
            VStack(alignment: .leading, spacing: HomeRhythm.title) {
                HomeSectionHeader(
                    title: seeded.seedTitle.map { String(localized: "Parce que tu as vu \($0)", bundle: .app) }
                        ?? String(localized: "Dans le même style", bundle: .app)
                )
                posterRail(seeded.items)
            }
        }
    }

    // MARK: - Tendances

    /// Le rang porte une information réelle — `trending/week` mesure un
    /// mouvement hebdomadaire, là où « populaire » bouge à peine d'un jour sur
    /// l'autre — d'où le chiffre affiché.
    @ViewBuilder
    private var trendingSection: some View {
        if !homeModel.rows.trending.isEmpty {
            VStack(alignment: .leading, spacing: HomeRhythm.title) {
                HomeSectionHeader(title: String(localized: "Tendances de la semaine", bundle: .app))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(homeModel.rows.trending.prefix(10).enumerated()), id: \.element.id) { index, item in
                            NavigationLink(value: item) {
                                VStack(alignment: .leading, spacing: 7) {
                                    ZStack(alignment: .topTrailing) {
                                        PosterTile(
                                            posterPath: item.posterPath,
                                            title: item.title,
                                            width: railWidth
                                        )
                                        .overlay(alignment: .bottomLeading) { seasonPlate(item) }
                                        LibraryMark(
                                            inGallery: libraryStore.isInGallery(item),
                                            inWatchlist: libraryStore.isInWatchlist(item)
                                        )
                                        .padding(6)
                                    }

                                    // Le rang est écrit au niveau de service, en
                                    // tête du titre : le chiffre géant en filigrane
                                    // mangeait une demi-affiche de largeur pour une
                                    // information qui tient en deux caractères.
                                    HStack(alignment: .top, spacing: 6) {
                                        // À l'encre et non à la lumière : un rang n'est
                                        // ni acquis ni vérifié, et dix rangs cyan
                                        // noyaient les points de la bibliothèque.
                                        Text(verbatim: "\(index + 1)")
                                            .planLabel()
                                            .monospacedDigit()
                                            .foregroundStyle(Ink.ink2)
                                        Text(item.title)
                                            .planFont(11)
                                            .foregroundStyle(Ink.ink)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(width: railWidth, height: posterTitleHeight, alignment: .topLeading)
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text(verbatim: "\(index + 1). \(posterAccessibilityLabel(item))"))
                            }
                            .buttonStyle(PressableScaleStyle(scale: 0.95))
                        }
                    }
                    .padding(.horizontal, 1)
                }
                .scrollClipDisabled()
            }
        }
    }

    // MARK: - Populaire

    private var popularSection: some View {
        VStack(alignment: .leading, spacing: HomeRhythm.title) {
            HomeSectionHeader(title: String(localized: "Populaire en ce moment", bundle: .app))

            platformRow

            posterRail(homeModel.popularItems) { item in
                Task { await homeModel.loadMorePopularIfNeeded(reaching: item) }
            }

            // Sous le bandeau d'erreur, « Rien à afficher » répétait la même
            // nouvelle avec une cause fausse : la liste n'est pas vide, elle
            // n'est pas arrivée.
            if homeModel.popularItems.isEmpty, !homeModel.loading, homeModel.errorMessage == nil {
                Text(emptyPopularMessage)
                    .planFont(12.5)
                    .foregroundStyle(Ink.ink2)
            }
        }
    }

    /// Le filtre ne se cache plus derrière un carré à curseurs : la ligne montre
    /// les plateformes retenues, et « Modifier » ouvre le sélecteur — le même
    /// que celui des réglages, désormais unique dans l'application.
    private var platformRow: some View {
        HStack(spacing: 9) {
            Text(selectedPlatforms.isEmpty
                 ? String(localized: "Toutes plateformes", bundle: .app)
                 : String(localized: "Mes plateformes", bundle: .app))
                .planLabel()
                .foregroundStyle(Ink.ink2)

            if !selectedPlatforms.isEmpty {
                HStack(spacing: 5) {
                    ForEach(selectedPlatforms.prefix(4)) { platform in
                        platformLogo(platform)
                    }
                    if selectedPlatforms.count > 4 {
                        Text(verbatim: "+\(selectedPlatforms.count - 4)")
                            .planFont(10)
                            .monospacedDigit()
                            .foregroundStyle(Ink.ink2)
                    }
                }
            }

            Spacer(minLength: 8)

            Button {
                showPlatformSheet = true
            } label: {
                Text("Modifier", bundle: .app)
                    .homeTextLink()
            }
            .buttonStyle(PressableScaleStyle())
            // Le même libellé que sur la liste d'un genre : c'est le même bouton.
            .accessibilityLabel(String(localized: "Modifier mes plateformes", bundle: .app))
        }
    }

    private var selectedPlatforms: [StreamingPlatform] {
        homeModel.availablePlatforms
            .filter { libraryStore.preferredPlatformIDs.contains($0.id) }
    }

    private func platformLogo(_ platform: StreamingPlatform) -> some View {
        Group {
            if let logoURL = platform.logoURL {
                PosterImageView(url: logoURL)
            } else {
                Text(platform.shortLabel.prefix(2))
                    .planFont(8, weight: .semibold)
                    .foregroundStyle(Ink.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Ink.ground3)
            }
        }
        .frame(width: 20, height: 20)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Ink.rule, lineWidth: 1)
        )
        .accessibilityLabel(platform.name)
    }

    private var emptyPopularMessage: String {
        libraryStore.preferredPlatformIDs.isEmpty
            ? String(localized: "Rien à afficher pour le moment.", bundle: .app)
            : String(localized: "Aucun film disponible sur tes plateformes en ce moment.", bundle: .app)
    }

    // MARK: - Parcourir

    private var browseSection: some View {
        VStack(alignment: .leading, spacing: HomeRhythm.title) {
            HomeSectionHeader(title: String(localized: "Parcourir", bundle: .app)) {
                NavigationLink(destination: HomeGenresListView(categories: homeModel.browseCategories, homeModel: homeModel)) {
                    Text("Tout voir", bundle: .app)
                        .homeTextLink()
                }
                .buttonStyle(PressableScaleStyle())
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(
                    rows: [GridItem(.fixed(browseRow), spacing: Metrics.gutter), GridItem(.fixed(browseRow), spacing: Metrics.gutter)],
                    spacing: Metrics.gutter
                ) {
                    ForEach(homeModel.browseCategories) { category in
                        NavigationLink(value: category) {
                            BrowseCardView(
                                title: category.title,
                                posterURL: homeModel.browsePosterURL(for: category.id)
                            )
                            .frame(width: widthClass.isWide ? 216 : 168)
                        }
                        .buttonStyle(PressableScaleStyle(scale: 0.96))
                    }
                }
                .frame(height: browseRow * 2 + Metrics.gutter)
                .padding(.horizontal, 1)
            }
            .scrollClipDisabled()
        }
        // Les couvertures ne se demandent qu'en approchant de la rangée, une
        // demi-hauteur d'écran avant elle : elles sont là quand on y arrive.
        .onGeometryChange(for: Bool.self) { section in
            let viewport = section.bounds(of: .scrollView(axis: .vertical))?.height ?? .infinity
            return section.frame(in: .scrollView(axis: .vertical)).minY < viewport * 1.5
        } action: { isNear in
            guard isNear else { return }
            Task { await homeModel.loadBrowseCoversIfNeeded() }
        }
    }

    // MARK: - Helpers

    /// - Parameter onReach: une affiche entre dans la rangée.
    private func posterRail(_ items: [MediaItem], onReach: ((MediaItem) -> Void)? = nil) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            // Paresseuse : « Populaire » compte cinquante affiches, toutes
            // chargées d'un coup alors que quatre tiennent à l'écran.
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(items) { item in
                    NavigationLink(value: item) {
                        VStack(alignment: .leading, spacing: 7) {
                            ZStack(alignment: .topTrailing) {
                                PosterTile(
                                    posterPath: item.posterPath,
                                    title: item.title,
                                    width: railWidth
                                )
                                .overlay(alignment: .bottomLeading) { seasonPlate(item) }
                                LibraryMark(
                                    inGallery: libraryStore.isInGallery(item),
                                    inWatchlist: libraryStore.isInWatchlist(item)
                                )
                                .padding(6)
                            }

                            Text(item.title)
                                .planFont(11)
                                .foregroundStyle(Ink.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                // Deux lignes réservées quoi qu'il arrive : sans
                                // hauteur fixe, un titre court et un titre long ne
                                // donnent pas la même hauteur de cellule, et les
                                // affiches se désalignent.
                                .frame(width: railWidth, height: posterTitleHeight, alignment: .topLeading)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(posterAccessibilityLabel(item))
                    }
                    .buttonStyle(PressableScaleStyle(scale: 0.95))
                    .onAppear { onReach?(item) }
                }
            }
        }
        // Une pile paresseuse ne crée que les affiches qui tombent dans le
        // cadre du défilement. Posé dans la marge de l'écran, ce cadre
        // s'arrêtait à 24 pt du bord : la quatrième affiche, à moitié dans la
        // marge, n'était jamais créée et laissait un vide que « Tendances »,
        // en pile ordinaire, n'avait pas. Le cadre va donc jusqu'aux bords et
        // la marge passe dans le contenu : même dessin, plus de trou.
        .contentMargins(.horizontal, Metrics.margin, for: .scrollContent)
        .padding(.horizontal, -Metrics.margin)
        .scrollClipDisabled()
    }

    /// Une série porte son nombre de saisons, en bas de l'affiche. Le point de
    /// la bibliothèque, en haut, garde son sens : il s'allume dès qu'une de
    /// ses saisons est rangée.
    @ViewBuilder
    private func seasonPlate(_ item: MediaItem) -> some View {
        if item.isSeries, let count = item.seasonCount, count > 0 {
            PosterPlate(text: count == 1
                        ? String(localized: "1 saison", bundle: .app)
                        : String(localized: "\(count) saisons", bundle: .app))
        }
    }

    /// Ce que VoiceOver lit d'une affiche : le titre une fois, puis ce que la
    /// bibliothèque en sait. Sans lui, l'affiche et la légende disaient chacune
    /// le titre, et le point était lu avant le nom du film.
    private func posterAccessibilityLabel(_ item: MediaItem) -> String {
        var label = item.title
        if item.isSeries, let count = item.seasonCount, count > 0 {
            label += ", " + (count == 1
                ? String(localized: "1 saison", bundle: .app)
                : String(localized: "\(count) saisons", bundle: .app))
        }
        if libraryStore.isInGallery(item) {
            label += String(localized: ", déjà vu", bundle: .app)
        } else if libraryStore.isInWatchlist(item) {
            label += String(localized: ", dans ta watchlist", bundle: .app)
        }
        return label
    }
}

// MARK: - Le rythme de l'accueil

/// Les deux écarts verticaux de l'accueil, et eux seuls.
///
/// Les légendes d'affiche réservent toujours deux lignes, si bien qu'un titre
/// court laisse déjà une ligne vide sous chaque rangée : l'écart entre deux
/// rangées s'y ajoute. À 30 points, plus les 44 points des liens « Tout voir »
/// et « Modifier » comptés dans la mise en page, une rangée et la suivante
/// étaient séparées de près de 55 points visibles.
enum HomeRhythm {
    /// Entre deux rangées.
    static let section: CGFloat = 24
    /// Entre le titre d'une rangée et ce qu'elle contient, et entre ses lignes.
    static let title: CGFloat = 12
}

/// Le titre d'une rangée de l'accueil, avec son lien éventuel à droite.
///
/// Un seul dessin pour toutes les rangées, celles de cette vue comme
/// « Profils à suivre » : trois copies avaient fini par ne plus avoir la même
/// hauteur, ni le même trait d'en-tête pour VoiceOver.
struct HomeSectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .planTitle(21)
                .foregroundStyle(Ink.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing
        }
    }
}

extension HomeSectionHeader where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

extension View {
    /// Un lien texte souligné, comme « Tout voir » ou « Modifier ».
    ///
    /// La cible fait 44 points de haut, mais la mise en page n'en compte que
    /// la hauteur du texte : la cible déborde sur l'écart qui l'entoure au
    /// lieu de l'agrandir. Le même procédé tenait déjà la largeur.
    func homeTextLink() -> some View {
        planFont(12)
            .foregroundStyle(Ink.ink2)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
            .padding(.horizontal, -8)
            .padding(.vertical, -15)
    }
}

/// Carte des sorties en salle.
///
/// Reste au format portrait — TMDB ne fournit qu'une affiche ici, et la rogner
/// en paysage ne donnerait qu'une bande horizontale souvent illisible. C'est le
/// bandeau d'ancienneté, pas le format, qui distingue cette rangée.
struct TheaterCardView: View {
    /// Les deux lignes de titre réservées sous l'affiche, qui grandissent
    /// avec le texte (Dynamic Type) pour que les rangées restent alignées.
    @ScaledMetric(relativeTo: .caption2) private var titleHeight = PosterCell.titleHeight
    private var posterTitleHeight: CGFloat { widthClass.isWide ? titleHeight * Wide.type : titleHeight }
    @Environment(\.horizontalSizeClass) private var widthClass
    let item: MediaItem
    let inGallery: Bool
    let inWatchlist: Bool

    private var width: CGFloat { widthClass.isWide ? 176 : 124 }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .topLeading) {
                PosterTile(posterPath: item.posterPath, title: item.title, width: width)

                if let freshness {
                    // Le voile de la nuit plutôt qu'un matériau translucide : la
                    // même lisibilité, dans la couleur de la marque.
                    Text(freshness)
                        .planLabel()
                        .foregroundStyle(Ink.ink)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(
                            Ink.ground.opacity(0.82),
                            in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                        )
                        .padding(6)
                }

                LibraryMark(inGallery: inGallery, inWatchlist: inWatchlist)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(width: width)

            Text(item.title)
                .planFont(11)
                .foregroundStyle(Ink.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, height: posterTitleHeight, alignment: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var label = item.title
        if let freshness { label += ", " + freshness }
        if inGallery {
            label += String(localized: ", déjà vu", bundle: .app)
        } else if inWatchlist {
            label += String(localized: ", dans ta watchlist", bundle: .app)
        }
        return label
    }

    /// « Cette semaine » puis « depuis N jours » — l'ancienneté est ce qui dit
    /// combien de temps il reste pour le voir, pas la date de sortie.
    private var freshness: String? {
        guard let releaseDate = item.releaseDate else { return nil }
        let formatter = DateFormatter()
        // Une date de TMDB, pas une date d'affichage : sous un calendrier
        // japonais ou bouddhiste, « yyyy » se lisait dans l'ère du téléphone et
        // l'ancienneté devenait « depuis 198 000 j ».
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "UTC")
        guard let date = formatter.date(from: releaseDate) else { return nil }

        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        guard days >= 0 else { return String(localized: "Bientôt", bundle: .app) }
        if days <= 7 { return String(localized: "Cette semaine", bundle: .app) }
        return String(localized: "Depuis \(days) j", bundle: .app)
    }
}

/// Ce qui relance le filtre de « Populaire ».
private struct StaleKey: Hashable {
    let active: Bool
    let visible: Bool
}

private struct RegionKey: Equatable {
    let loaded: Bool
    let visible: Bool
    let region: String
}

private struct PopularFilterKey: Equatable {
    let loaded: Bool
    let visible: Bool
    let platforms: Set<String>
}
