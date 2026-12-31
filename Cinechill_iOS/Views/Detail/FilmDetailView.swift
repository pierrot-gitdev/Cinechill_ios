import SwiftUI

/// La fiche film — « La Fiche ».
///
/// Point d'arrivée de **tous** les parcours : accueil, deck, galerie, watchlist,
/// notification, profil d'un ami. C'est l'écran le plus vu de l'application, et
/// il n'a qu'un but : décider.
///
/// Trois décisions structurent le dessin :
///
/// - **La décision tient le plancher, et n'en bouge plus.** On peut dérouler le
///   synopsis, le casting, les plateformes : où est le film, et ce qu'on peut en
///   faire, restent sous le pouce. C'était le seul écran de l'app dont l'action principale pouvait
///   sortir du champ.
/// - **Un seul accent.** L'écran comptait le vert du « vu », le bleu du « à
///   voir », l'indigo du bloc galerie et des plateformes, le jaune de l'étoile et
///   le cyan du bouton recommander. L'état sélectionné n'est plus une teinte mais
///   un aplat d'encre — la paire `PlanButton` / `PlanSecondaryButton` du parcours
///   d'authentification, reprise sans un composant de plus.
/// - **Le plafond est celui de l'app.** En haut de page le backdrop est nu, avec
///   les seules actions gravées ; passé le héros, le filet et le titre se posent.
///   La fiche était le seul écran à porter un bouton rond flottant.
struct FilmDetailView: View {
    let item: MediaItem
    /// Ouverte depuis la question du lendemain : les quatre réponses passent
    /// en tête, sous le héros, jusqu'à ce qu'on en ait choisi une.
    var asksVerdict: Bool = false

    @EnvironmentObject private var libraryStore: LibraryStore
    @EnvironmentObject private var socialStore: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    /// L'artiste du hall dont on ouvre la page depuis la fiche.
    @State private var openedArtist: CastPerson?
    @State private var detail: TMDBDetailResponse?
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var showComposer = false
    /// Le moins, à une seule vue : le film n'aurait plus été vu du tout. Il
    /// quitterait la galerie, on le demande avant.
    @State private var confirmsRemoval = false
    @State private var outcome: SuggestionOutcome?
    /// La saga proposée après un « Vu », s'il y en a une. Elle ne se propose
    /// qu'une fois par visite de la fiche : on ne la repose pas à chaque
    /// aller-retour sur le bouton.
    @State private var sagaOffer: SagaOffer?
    @State private var hasOfferedSaga = false
    /// « Vu » touché avant l'arrivée de la fiche, qui seule connaît la saga.
    @State private var awaitsSaga = false
    /// Position du haut du contenu par rapport au haut de l'écran. Sert au seul
    /// mouvement de l'écran : la matérialisation du plafond.
    @State private var scrollOffset: CGFloat = 0
    /// Les réponses du lendemain sont encore affichées.
    @State private var showsVerdict = true
    /// « Lequel est le plus sombre ? », posée à la place de la question du
    /// lendemain une fois celle-ci répondue, si le serveur en a une.
    @State private var darkerQuestion: CineMatchDarkerQuestion?
    /// La clé YouTube de la bande-annonce qui joue, s'il y en a une.
    @State private var playingTrailer: String?
    private let cineMatchClient: any CineMatchFetching = BackendCineMatchClient()

    @Environment(\.horizontalSizeClass) private var widthClass
    private var isWide: Bool { widthClass.isWide }
    private var heroHeight: CGFloat { DetailHero.height(isWide: isWide) }
    /// La taille réelle du titre, qui suit Dynamic Type. Le héros grandit du
    /// surplus de ses trois lignes : à hauteur fixe, un titre agrandi montait
    /// jusque sous les boutons du haut.
    @ScaledMetric(relativeTo: .title2) private var heroTitleSize: CGFloat = 24
    private var heroFrameHeight: CGFloat { heroHeight + max(0, heroTitleSize - 24) * 3 }

    /// Le détail complète l'item sans l'écraser. Les genres de l'item passent
    /// d'abord, ceux du détail quand l'item arrive sans (un récent de la
    /// recherche) : `genreIds: []` à l'écriture de « Vu » ou « À voir »
    /// faussait genres exclus, badges et profil CinéMatch.
    private var displayItem: MediaItem {
        guard let detail else { return item }
        let fresh = detail.asMediaItem(mediaType: item.mediaType)
        return MediaItem(
            tmdbId: fresh.tmdbId,
            mediaType: fresh.mediaType,
            title: fresh.title,
            posterPath: fresh.posterPath ?? item.posterPath,
            overview: fresh.overview ?? item.overview,
            voteAverage: fresh.voteAverage ?? item.voteAverage,
            voteCount: fresh.voteCount ?? item.voteCount,
            genreIds: item.genreIds.isEmpty ? fresh.genreIds : item.genreIds,
            releaseDate: fresh.releaseDate ?? item.releaseDate
        )
    }

    /// « Tu l'as regardé ? » est à l'écran : « Je l'ai vu » se tait en bas, il
    /// répondrait à la même question sans l'avis.
    private var isAskingVerdict: Bool { asksVerdict && showsVerdict }

    /// Avant sa sortie, un film ne peut qu'être mis de côté.
    private var isReleased: Bool { TVDate.isOut(displayItem.releaseDate) }

    private var currentStatus: DetailStatus {
        if libraryStore.isInGallery(displayItem) { return .seen }
        if libraryStore.isInWatchlist(displayItem) { return .toWatch }
        return .none
    }

    /// De 0 (backdrop nu) à 1 (plafond posé). La bascule se joue sur les 90
    /// derniers points du héros : assez long pour ne pas clignoter, assez court
    /// pour que le titre soit là quand on en a besoin.
    private var ceilingProgress: Double {
        let start = heroHeight - 130
        let travel: CGFloat = 90
        return Double(min(1, max(0, (-scrollOffset - start) / travel)))
    }

    var body: some View {
        ZStack(alignment: .top) {
            PlanGround().ignoresSafeArea()
            content
            // Le plafond des trois fiches : celui de la fiche film en était une
            // copie, et ses cibles de 34 pt n'avaient pas suivi.
            DetailCeiling(
                title: displayItem.title,
                progress: ceilingProgress,
                onBack: { dismiss() },
                onTrailer: trailerAction
            )
        }
        .safeAreaInset(edge: .bottom) { decisionFloor }
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottom) { outcomeBanner }
        .trailerTheater($playingTrailer)
        .sheet(isPresented: $showComposer) {
            SuggestionComposerSheet(item: displayItem) { result in
                guard !result.isSilent else { return }
                withAnimation(.easeOut(duration: 0.25)) { outcome = result }
            }
            .environmentObject(socialStore)
        }
        // La fiche est le second endroit où un « vu » peut ouvrir une saga, et
        // c'est le même composant qu'au deck : ranger un film n'a pas deux
        // suites possibles selon l'écran d'où on l'a rangé.
        .sheet(item: $sagaOffer) { offer in
            SagaSheet(offer: offer, onClose: { sagaOffer = nil })
                .environmentObject(libraryStore)
        }
        .task { await loadDetail() }
        .task(id: outcome) {
            guard outcome != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.easeOut(duration: 0.25)) { outcome = nil }
        }
    }

    // MARK: - Le contenu

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Sonde de défilement : le seul mouvement de l'écran en dépend.
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: HeroOffsetKey.self,
                        value: proxy.frame(in: .named("fiche")).minY
                    )
                }
                .frame(height: 0)

                hero

                VStack(alignment: .leading, spacing: 0) {
                    if isAskingVerdict {
                        FilmVerdictPrompt(item: displayItem) {
                            withAnimation(Metrics.unfold) { showsVerdict = false }
                            Task { await askDarker() }
                        }
                        .transition(.opacity)
                    } else if let darkerQuestion {
                        DarkerQuestionPrompt(question: darkerQuestion, client: cineMatchClient) {
                            withAnimation(Metrics.unfold) { self.darkerQuestion = nil }
                        }
                        .transition(.opacity)
                    }
                }
                .wideColumn(Wide.page)

                // Sur iPad, les faits et les plateformes passent à droite du
                // synopsis et du casting. Sur iPhone, tout reste empilé dans
                // le même ordre.
                SideBySide(isEnabled: isWide) {
                    VStack(alignment: .leading, spacing: 0) {
                        generique

                        if errorMessage != nil, !loading {
                            DetailLoadFailure(
                                message: String(localized: "On n'a pas pu charger ce film.", bundle: .app),
                                retry: { Task { await loadDetail() } }
                            )
                        }

                        if let connection = galleryConnection {
                            remark(connection)
                        }

                        hallLine

                        if let entry = libraryStore.watchlistEntry(for: displayItem) {
                            DetailSocialSourceLink(entry: entry)
                        }

                        // Au-dessus du synopsis : c'est la seule information de la
                        // moitié basse qui serve tout de suite.
                        if let detail {
                            DetailProvidersRow(
                                providers: detail.watchProvidersFR ?? [],
                                rentals: detail.rentProviders ?? [],
                                isKnown: detail.offersKnown ?? false,
                                isReleased: isReleased,
                                preferredIDs: libraryStore.preferredPlatformIDs,
                                title: displayItem.title
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        synopsisSection

                        let cast = detail?.credits?.cast ?? []
                        let directors = detail?.credits?.directors ?? []
                        if !cast.isEmpty || !directors.isEmpty {
                            DetailCast(cast: cast, directors: directors)
                        }
                    }
                }
                .wideColumn(Wide.page)
            }
            .padding(.bottom, 32)
        }
        .coordinateSpace(name: "fiche")
        .onPreferenceChange(HeroOffsetKey.self) { scrollOffset = $0 }
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.hidden)
    }

    // MARK: - Le héros

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: heroFrameHeight)
                .overlay { backdrop }
                .clipped()
                .overlay(scrim)

            HStack(alignment: .bottom, spacing: isWide ? 24 : 14) {
                PosterTile(
                    posterPath: detail?.posterPath ?? item.posterPath,
                    title: displayItem.title,
                    width: isWide ? DetailHero.widePosterWidth : DetailHero.posterWidth
                )

                VStack(alignment: .leading, spacing: 7) {
                    Text(displayItem.title)
                        .planTitle(isWide ? 36 : 24)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(3)
                        .minimumScaleFactor(0.75)

                    if let tagline = detail?.tagline, !tagline.isEmpty {
                        Text(tagline)
                            .planFont(isWide ? 14 : 12)
                            .foregroundStyle(Ink.ink2)
                            .lineLimit(2)
                    }
                }
                .padding(.bottom, 2)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.bottom, 14)
            .wideColumn(Wide.page)
        }
        .frame(height: heroFrameHeight)
    }

    @ViewBuilder
    private var backdrop: some View {
        if let url = detail?.backdropURL {
            PosterImageView(url: url.backdrop(isWide: isWide))
        } else {
            // Sans backdrop, la nuit plutôt qu'un dégradé inventé : c'est le
            // fond de l'app, et l'affiche suffit à porter le héros.
            Ink.ground
        }
    }

    private var scrim: some View {
        LinearGradient(
            stops: [
                .init(color: Ink.ground.opacity(0.55), location: 0),
                .init(color: Ink.ground.opacity(0.10), location: 0.30),
                .init(color: Ink.ground.opacity(0.80), location: 0.78),
                .init(color: Ink.ground, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }

    // MARK: - Le générique

    /// Année, durée, genre, réalisateur : les faits, au niveau de service. La
    /// note perd son étoile jaune — c'était le dernier meuble d'app générique de
    /// l'écran — et devient un nombre, avec son dénominateur en ardoise.
    private var generique: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !facts.isEmpty {
                Text(facts)
                    .planLabel()
                    .foregroundStyle(Ink.ink2)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if let rating = detail?.voteAverage ?? item.voteAverage, rating > 0 {
                    Text(rating.formatted(.number.precision(.fractionLength(1))))
                        .planTitle(22)
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink)

                    Text(voteText)
                        .planFont(11)
                        .foregroundStyle(Ink.ink2)
                }

                Spacer(minLength: 0)

                if loading {
                    CinechillSpinner(size: 15)
                }
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 20)
    }

    private var facts: String {
        var parts: [String] = []
        let year = detail?.displayYear ?? item.displayYear
        if !year.isEmpty, year != "—" { parts.append(year) }
        if let runtime = detail?.runtimeText { parts.append(runtime) }
        if let genres = detail?.genreNames, !genres.isEmpty {
            parts.append(genres.prefix(2).joined(separator: ", "))
        }
        // Avec son portrait dans la rangée du bas, il n'est pas écrit deux fois.
        if detail?.credits?.directors?.isEmpty ?? true, let director = detail?.director, !director.isEmpty {
            parts.append(director)
        }
        return parts.joined(separator: " · ")
    }

    private var voteText: String {
        guard let count = detail?.voteCount, count > 0 else { return String(localized: "/ 10", bundle: .app) }
        // Le nombre passe en `%@`, formaté : le catalogue ne peut pas en tirer le pluriel.
        if count == 1 { return String(localized: "/ 10 · 1 vote", bundle: .app) }
        return String(localized: "/ 10 · \(count.formatted(.number.grouping(.automatic))) votes", bundle: .app)
    }

    // MARK: - Le hall of fame

    /// Le film est de quelqu'un du hall, ou le rapproche de son entrée : qui,
    /// et où l'on en est.
    @ViewBuilder
    private var hallLine: some View {
        let library = libraryStore.galleryIDs
        if let entry = HallOfFameStore.shared.entry(for: displayItem) {
            hallLine(
                entry.artist,
                String(localized: "\(entry.artist.name) est dans ton hall of fame", bundle: .app),
                ArtistProgress(entry.titles, in: library).shortText
            )
        } else if let (artist, progress) = HallOfFameStore.shared.nearest(for: displayItem, in: library) {
            hallLine(
                artist,
                progress.remaining == 1 && !library.contains(displayItem.id)
                    ? String(localized: "Avec ce film, \(artist.name) entre dans ton hall of fame", bundle: .app)
                    : progress.remaining == 1
                    ? String(localized: "\(artist.name) : encore 1 film avant son entrée dans ton hall of fame", bundle: .app)
                    : String(localized: "\(artist.name) : encore \(progress.remaining) films avant son entrée dans ton hall of fame", bundle: .app),
                String(localized: "\(progress.seen) sur \(progress.need)", bundle: .app)
            )
        }
    }

    private func hallLine(_ artist: HallArtist, _ title: String, _ detail: String) -> some View {
        Button { openedArtist = CastPerson(artist) } label: {
            HStack(spacing: 12) {
                HallPortrait(artist)
                    .frame(width: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title)
                        .planFont(14, weight: .medium)
                        .foregroundStyle(Ink.ink)
                    Text(verbatim: detail)
                        .planFont(12.5)
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink2)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .accessibilityElement(children: .combine)
        .accessibilityHint(String(localized: "Affiche ses films et ses séries", bundle: .app))
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 20)
        .fullScreenCover(item: $openedArtist) { person in
            PersonSheet(person: person)
                .environmentObject(libraryStore)
                .environmentObject(socialStore)
        }
    }

    // MARK: - La remarque

    /// Ce qui distingue la fiche d'une page TMDB : elle sait ce que vous avez
    /// déjà vu. Calculé en local, sans un appel réseau de plus.
    ///
    /// Ce n'était pas une carte. Une carte annonce une information du même poids
    /// que le reste de l'écran ; ceci est une remarque — une ligne, précédée du
    /// point de lumière, qui dit partout dans l'app la même chose : *acquis*.
    private func remark(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            PlanLight().padding(.top, 6)

            Text(text)
                .planFont(13)
                .foregroundStyle(Ink.ink2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 18)
        .accessibilityElement(children: .combine)
    }

    /// Un nombre, pas un rang : « 4ᵉ horreur » ne se dit pas, et le premier
    /// thriller rangé devenait le 42ᵉ. Des films seuls : une saison n'est pas
    /// « un film de ce genre ».
    private var galleryConnection: String? {
        // Sans le film lui-même : on l'ajoute au compte une fois vu.
        let others = libraryStore.galleryFilms.filter { $0.id != displayItem.id }
        guard others.count >= 3, let genreID = displayItem.genreIds.first else { return nil }
        let isSeen = currentStatus == .seen
        let sameGenre = others.filter { $0.genreIds.contains(genreID) }

        if let decade = decadeOfItem {
            let count = sameGenre.filter { decadeOf($0.releaseDate) == decade }.count
            // En texte : un nombre prend un séparateur, « les années 1 990 ».
            let years = String(decade)
            if count >= 2 {
                return isSeen
                    ? String(localized: "Tu as \(count + 1) films de ce genre des années \(years) dans ta galerie.", bundle: .app)
                    : String(localized: "Tu as déjà vu \(count) films de ce genre sortis dans les années \(years).", bundle: .app)
            }
        }

        guard sameGenre.count >= 3 else { return nil }
        return isSeen
            ? String(localized: "Tu as \(sameGenre.count + 1) films de ce genre dans ta galerie.", bundle: .app)
            : String(localized: "Tu as déjà \(sameGenre.count) films de ce genre dans ta galerie.", bundle: .app)
    }

    private var decadeOfItem: Int? {
        decadeOf(detail?.releaseDate ?? item.releaseDate)
    }

    private func decadeOf(_ releaseDate: String?) -> Int? {
        guard let releaseDate, releaseDate.count >= 4,
              let year = Int(releaseDate.prefix(4)) else { return nil }
        return year / 10 * 10
    }

    // MARK: - Synopsis

    @ViewBuilder
    private var synopsisSection: some View {
        if let text = detail?.overview ?? item.overview, !text.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PlanEdge().padding(.horizontal, Metrics.margin)

                Text("Synopsis", bundle: .app)
                    .planLabel()
                    .foregroundStyle(Ink.ink2)
                    .padding(.top, 20)
                    .padding(.bottom, 12)

                Text(text)
                    .planFont(14)
                    .foregroundStyle(Ink.ink2)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 24)
        }
    }

    // MARK: - Le plancher de décision

    /// **Le cœur de l'écran.** Il dit où est le film, puis ce qu'on peut en
    /// faire, et rien d'autre.
    ///
    /// L'ancien plancher posait « Vu » et « À voir » côte à côte, à égalité,
    /// et rien ne disait qu'ils rangeaient le film dans deux endroits qui
    /// s'excluent, ni lequel il occupait. Désormais :
    ///
    /// - une ligne nomme l'endroit (« Dans ta watchlist », « Vu, dans ta
    ///   galerie ») et porte le geste inverse, écrit en toutes lettres ;
    /// - sous elle, l'action suivante, une seule, au plein : « Je l'ai vu »
    ///   pour un film en attente, « Recommander à un ami » pour un film vu.
    ///   Recommander devient l'action principale d'un film vu : c'est ce
    ///   qu'on peut encore en faire, et un bouton-icône ne le disait pas.
    ///
    /// Un film vu peut aussi se revoir : « Revoir » l'ajoute à la watchlist
    /// sans le sortir de la galerie. Il a alors ses deux lignes, et l'action
    /// au plein devient « Je l'ai revu », qui ajoute une vue au compteur.
    private var decisionFloor: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                if currentStatus != .none {
                    VStack(alignment: .leading, spacing: 2) {
                        if currentStatus == .seen { seenLine }
                        if currentStatus == .toWatch || isToRewatch { placementLine }
                        if let entry = watchlistEntry, let expiry = entry.expiry() {
                            expiryLine(expiry, entry: entry)
                        }
                    }
                    .transition(.opacity)
                }
                actionRow
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .wideColumn(Wide.actions + 2 * Metrics.margin)
            // Aux tailles d'accessibilité, la barre prenait la moitié de l'écran et
            // cachait la fiche : son texte s'arrête un cran avant.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        // Le voile laisse passer le toucher, le plancher non : un doigt à côté
        // d'un bouton n'ouvre pas ce qui défile derrière.
        .contentShape(Rectangle())
        .background { PlanFloorVeil() }
        .animation(Metrics.shift, value: currentStatus)
        .animation(Metrics.shift, value: pendingTarget)
        .animation(Metrics.shift, value: watchlistEntry?.expiresAt)
        .animation(Metrics.shift, value: isToRewatch)
        .alert(
            String(localized: "Retirer de ta galerie", bundle: .app),
            isPresented: $confirmsRemoval
        ) {
            Button(String(localized: "Retirer", bundle: .app), role: .destructive) {
                libraryStore.removeFromGallery(displayItem)
            }
            Button(String(localized: "Annuler", bundle: .app), role: .cancel) {}
        } message: {
            if libraryStore.isLoved(displayItem) {
                Text("Le film quitte ta galerie, et ton coup de cœur avec lui.", bundle: .app)
            } else {
                Text("Le film ne comptera plus comme vu.", bundle: .app)
            }
        }
    }

    // MARK: - Déjà vu, et combien de fois

    private var isToRewatch: Bool { libraryStore.isToRewatch(displayItem) }

    /// « Vu, dans ta galerie », et le compteur de vues à droite. Il passe
    /// dessous quand les deux ne tiennent pas sur la ligne.
    private var seenLine: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                placementLabel(seen: true)
                Spacer(minLength: 8)
                viewCounter
            }
            VStack(alignment: .leading, spacing: 2) {
                placementLabel(seen: true)
                viewCounter.padding(.leading, 8)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var viewCounter: some View {
        let count = max(1, libraryStore.viewCount(of: displayItem))
        let isWriting = libraryStore.isViewCountPending(id: displayItem.id)
            || (pendingTarget == LibraryStore.MediaStatus.none && !isToRewatch)
        let label = String(localized: "\(count) fois", bundle: .app)

        return HStack(spacing: 0) {
            counterButton("minus") {
                if count > 1 { changeViewCount(to: count - 1) } else { confirmsRemoval = true }
            }

            // Le compte garde sa place pendant l'écriture : les deux boutons
            // ne glissent pas sous le doigt.
            Text(label)
                .planFont(13, weight: .medium)
                .monospacedDigit()
                .foregroundStyle(Ink.ink)
                .fixedSize()
                .opacity(isWriting ? 0 : 1)
                .overlay { if isWriting { CinechillSpinner(size: 13) } }
                .frame(minWidth: 46)

            counterButton("plus") { changeViewCount(to: count + 1) }
                .disabled(count >= GalleryEntry.viewCounts.upperBound)
        }
        .disabled(isWriting || isPending)
        // Les cibles de 44 pt débordent de la ligne sans la faire grandir.
        .padding(.vertical, -6)
        .padding(.trailing, -8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Nombre de fois où tu l'as vu", bundle: .app))
        .accessibilityValue(isWriting ? String(localized: "Enregistrement…", bundle: .app) : label)
        .accessibilityAdjustableAction { direction in
            guard !isWriting, !isPending else { return }
            switch direction {
            case .increment: changeViewCount(to: count + 1)
            case .decrement: if count > 1 { changeViewCount(to: count - 1) }
            @unknown default: break
            }
        }
        .accessibilityAction(named: String(localized: "Retirer de ma galerie", bundle: .app)) {
            confirmsRemoval = true
        }
    }

    private func counterButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .planFont(11, weight: .semibold)
                .foregroundStyle(Ink.ink)
                .frame(width: 28, height: 28)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                        .strokeBorder(Ink.ruleSet, lineWidth: 1)
                )
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.94))
    }

    private func changeViewCount(to count: Int) {
        Haptics.impact(.light)
        libraryStore.setViewCount(displayItem, to: count)
    }

    /// Où est le film, et le chemin du retour. Le point dit la même chose
    /// que partout : plein pour « vu », creux pour « prévu ». Quand les deux
    /// ne tiennent pas sur une ligne (petit écran, texte agrandi), le lien
    /// passe dessous plutôt que de se tronquer.
    private var placementLine: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                placementLabel(seen: false)
                Spacer(minLength: 8)
                placementReturn
            }
            VStack(alignment: .leading, spacing: 4) {
                placementLabel(seen: false)
                placementReturn
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var watchlistEntry: WatchlistEntry? {
        guard currentStatus == .toWatch || isToRewatch else { return nil }
        return libraryStore.watchlistEntry(for: displayItem)
    }

    /// Combien de temps le film reste dans la watchlist, sous l'endroit qui le
    /// nomme, et de quoi le garder quand il part bientôt. Aligné sur le texte
    /// au-dessus, après le point.
    private func expiryLine(_ expiry: WatchlistExpiry, entry: WatchlistEntry) -> some View {
        let label = Text(expiry.label)
            .planFont(13)
            .monospacedDigit()
            .foregroundStyle(expiry.isSoon ? Ink.warn : Ink.ink2)

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                label.fixedSize()
                Spacer(minLength: 8)
                if expiry.isSoon { WatchlistKeepButton(entry: entry).fixedSize() }
            }
            VStack(alignment: .leading, spacing: 4) {
                label.fixedSize(horizontal: false, vertical: true)
                if expiry.isSoon { WatchlistKeepButton(entry: entry) }
            }
        }
        .padding(.leading, 16)
        .accessibilityElement(children: .contain)
    }

    private var isRenewing: Bool {
        watchlistEntry.map { libraryStore.isRenewing($0) } ?? false
    }

    private func placementLabel(seen: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Group {
                if seen { PlanLight() } else { PlanLightOutline() }
            }
            .accessibilityHidden(true)

            Text(seen
                 ? String(localized: "Vu, dans ta galerie", bundle: .app)
                 : isToRewatch
                     ? String(localized: "À revoir, dans ta watchlist", bundle: .app)
                     : String(localized: "Dans ta watchlist", bundle: .app))
                .planFont(13)
                .foregroundStyle(Ink.ink2)
                .fixedSize()
        }
    }

    /// Sortir de la watchlist. Un film à revoir reste dans la galerie.
    @ViewBuilder
    private var placementReturn: some View {
        if isPending, pendingTarget != .seen {
            CinechillSpinner(size: 13)
                .frame(height: 28)
        } else {
            Button {
                Haptics.impact(.light)
                libraryStore.removeFromWatchlist(displayItem)
            } label: {
                Text("Retirer", bundle: .app)
                    .planFont(13, weight: .medium)
                    .foregroundStyle(Ink.ink)
                    .fixedSize()
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                    }
                    .frame(minHeight: 28)
                    // 44 pt de cible autour d'un lien de 13 pt.
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(PressableScaleStyle(scale: 0.96))
            .disabled(isPending || isRenewing)
            .accessibilityHint(isToRewatch
                               ? String(localized: "Le film reste dans ta galerie", bundle: .app)
                               : "")
        }
    }

    @ViewBuilder
    private var actionRow: some View {
        switch currentStatus {
        case .none:
            HStack(spacing: Metrics.gutter) {
                if isReleased, !isAskingVerdict {
                    DetailFloorButton(
                        title: String(localized: "Je l'ai vu", bundle: .app),
                        style: .line,
                        isWaiting: pendingTarget == .seen
                    ) { markSeen() }
                }
                DetailFloorButton(
                    title: String(localized: "Je veux le voir", bundle: .app),
                    style: .line,
                    isWaiting: pendingTarget == .toWatch
                ) {
                    Haptics.impact(.medium)
                    libraryStore.addToWatchlist(displayItem)
                }
            }
            .disabled(isPending)

        case .toWatch:
            if isReleased, !isAskingVerdict {
                DetailFloorButton(
                    title: String(localized: "Je l'ai vu", bundle: .app),
                    style: .paper,
                    isWaiting: pendingTarget == .seen
                ) { markSeen() }
                .disabled(isPending || isRenewing)
            }

        case .seen:
            // Le coup de cœur et la recommandation n'existent que pour un film
            // vu : « on n'aime et on ne recommande que ce qu'on a vu » n'est
            // jamais énoncé, c'est simplement vrai à l'écran.
            //
            // En texte très agrandi, l'action au plein prend sa ligne : à
            // trois sur la même, chacune finissait en deux lettres.
            if typeSize.isAccessibilitySize {
                VStack(spacing: Metrics.gutter) {
                    HStack(spacing: Metrics.gutter) {
                        opinionButtons
                        seenSideButton
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    seenMainButton
                }
            } else {
                HStack(spacing: Metrics.gutter) {
                    opinionButtons
                    seenSideButton
                    seenMainButton
                }
            }
        }
    }

    /// Au trait : « Revoir », ou « Recommander » quand le film attend déjà
    /// d'être revu.
    @ViewBuilder
    private var seenSideButton: some View {
        if isToRewatch {
            DetailFloorButton(
                title: String(localized: "Recommander", bundle: .app),
                style: .line
            ) { showComposer = true }
        } else {
            rewatchButton
        }
    }

    /// Au plein : recommander, ou dire qu'on l'a revu.
    @ViewBuilder
    private var seenMainButton: some View {
        if isToRewatch {
            DetailFloorButton(
                title: String(localized: "Je l'ai revu", bundle: .app),
                style: .paper,
                isWaiting: pendingTarget == .seen
            ) { markSeen() }
            .disabled(isPending || isRenewing)
        } else {
            recommendButton
        }
    }

    /// « Revoir » : le film rejoint la watchlist et reste dans la galerie. Sa
    /// largeur est celle de son mot, la recommandation prend le reste.
    private var rewatchButton: some View {
        let isWaiting = pendingTarget == .toWatch
        return Button {
            Haptics.impact(.medium)
            libraryStore.rewatch(displayItem)
        } label: {
            Text("Revoir", bundle: .app)
                .planFont(14)
                .foregroundStyle(Ink.ink)
                .fixedSize()
                .opacity(isWaiting ? 0 : 1)
                .overlay { if isWaiting { CinechillSpinner(size: 14) } }
                .padding(.horizontal, 16)
                .frame(minHeight: Metrics.control)
                .background(Ink.ground, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                        .strokeBorder(Ink.ruleSet, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
        .disabled(isPending)
        .transition(.opacity)
        .accessibilityHint(String(localized: "Ajoute le film à ta watchlist. Il reste dans ta galerie.", bundle: .app))
        .accessibilityValue(isWaiting ? String(localized: "Enregistrement…", bundle: .app) : "")
    }

    /// L'action principale d'un film vu : le seul aplat clair du plancher,
    /// avec son verbe. L'icône seule ne se lisait pas comme « recommander ».
    private var recommendButton: some View {
        Button {
            Haptics.impact(.light)
            showComposer = true
        } label: {
            // À côté de « Revoir », la phrase entière ne tient pas partout :
            // elle se raccourcit au lieu de se couper.
            ViewThatFits(in: .horizontal) {
                recommendLabel(String(localized: "Recommander à un ami", bundle: .app), showsIcon: true)
                recommendLabel(String(localized: "Recommander", bundle: .app), showsIcon: true)
                recommendLabel(String(localized: "Recommander", bundle: .app), showsIcon: false)
            }
            .padding(.horizontal, 8)
            .foregroundStyle(Ink.ground)
            .frame(maxWidth: .infinity)
            .frame(minHeight: Metrics.control)
            .background(Ink.paper, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
        .transition(.opacity)
    }

    private func recommendLabel(_ title: String, showsIcon: Bool) -> some View {
        HStack(spacing: 9) {
            if showsIcon {
                CinechillHallIconView(.recommander)
                    .frame(width: 17, height: 17)
            }
            Text(title)
                .planFont(14.5, weight: .semibold)
                .lineLimit(1)
        }
    }

    /// Ce qu'on en a pensé, à côté de la recommandation : un cœur, un pouce
    /// baissé, et rien d'obligatoire. Toucher l'avis posé le retire, toucher
    /// l'autre le remplace. C'est le remplissage qui porte l'état, la teinte ne
    /// fait que l'appuyer.
    ///
    /// Un film à revoir a déjà deux boutons longs à côté : il ne garde que
    /// l'avis posé, ou le cœur.
    private var opinionButtons: some View {
        let current = libraryStore.opinion(of: displayItem)
        let pending = libraryStore.pendingOpinion(of: displayItem)
        let shown: [LibraryStore.Opinion] = !isToRewatch
            ? [.loved, .disliked]
            : [current == .disliked ? .disliked : .loved]

        return HStack(spacing: 0) {
            ForEach(shown, id: \.self) { opinion in
                opinionButton(
                    opinion, isSet: current == opinion,
                    // Un avis retiré : c'est le bouton touché qui attend.
                    isWaiting: pending == opinion || (pending == LibraryStore.Opinion.none && current == opinion)
                )
            }
        }
        .background(Ink.ground, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Ink.ruleSet, lineWidth: 1)
        )
        .fixedSize()
        // Un second tap pendant l'écriture en lançait une seconde, contraire,
        // dont personne ne contrôle l'ordre d'arrivée.
        .disabled(pending != nil)
        .transition(.opacity)
        .animation(Metrics.shift, value: current)
        .animation(Metrics.shift, value: pending)
    }

    private func opinionButton(
        _ opinion: LibraryStore.Opinion, isSet: Bool, isWaiting: Bool
    ) -> some View {
        let tint = opinion == .loved ? DetailLoveButton.tint : Ink.ink
        return Button {
            Haptics.impact(.light, intensity: isSet ? 0.5 : 0.8)
            libraryStore.setOpinion(displayItem, isSet ? .none : opinion)
        } label: {
            // Pendant l'écriture le faisceau prend la place du signe, qui ne
            // change qu'une fois Firestore revenu.
            Group {
                if isWaiting {
                    CinechillSpinner(size: 14)
                } else if opinion == .loved {
                    DetailHeartShape()
                        .stroke(
                            isSet ? tint : Ink.ink,
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                        )
                        .background(DetailHeartShape().fill(isSet ? tint : .clear))
                        .frame(width: 18, height: 16)
                } else {
                    Image(systemName: isSet ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                        .font(.system(size: 16, weight: .regular)) // la taille du cœur
                        .foregroundStyle(Ink.ink)
                }
            }
            .frame(width: isToRewatch ? 52 : 46, height: Metrics.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.94))
        .accessibilityLabel(
            opinion == .loved
                ? String(localized: "Coup de cœur", bundle: .app)
                : String(localized: "Pas aimé", bundle: .app)
        )
        .accessibilityAddTraits(isSet ? .isSelected : [])
        .accessibilityHint(isSet ? String(localized: "Touche pour le retirer", bundle: .app) : "")
        .accessibilityValue(isWaiting ? String(localized: "Enregistrement…", bundle: .app) : "")
    }

    /// L'écriture en cours, s'il y en a une. Tout le plancher se fige
    /// pendant ce temps : deux écritures concurrentes sur le même film
    /// arriveraient dans un ordre que personne ne contrôle.
    private var pendingTarget: LibraryStore.MediaStatus? {
        libraryStore.pendingStatus(for: displayItem)
    }

    private var isPending: Bool { pendingTarget != nil }

    private func markSeen() {
        Haptics.impact(.medium)
        // Revu, il a déjà eu droit à la question de la saga.
        let isFirstTime = currentStatus != .seen
        // La fiche est le seul écran à connaître le réalisateur et la saga :
        // c'est ici qu'ils entrent en galerie, pour les badges « Signature »
        // et « L'Intégrale ».
        libraryStore.addToGallery(
            displayItem,
            director: detail?.director,
            collectionID: detail?.collectionID,
            collectionTotal: detail?.collectionCount
        )
        guard isFirstTime else { return }
        // La fiche n'est pas encore là : la question attend son arrivée.
        if detail == nil { awaitsSaga = true } else { offerSagaIfAny() }
    }

    /// « Tu l'as vu. Et le reste de la saga ? » La question ne se pose qu'une
    /// fois, et seulement si la saga compte au moins deux autres opus — sans
    /// quoi la feuille s'ouvrirait pour ne rien proposer.
    private func offerSagaIfAny() {
        guard !hasOfferedSaga,
              let collectionID = detail?.collectionID,
              (detail?.collectionCount ?? 0) >= 2 else { return }
        hasOfferedSaga = true
        let offer = SagaOffer(
            source: .collection(collectionID),
            originID: displayItem.id,
            title: displayItem.title
        )
        let owned = Set(libraryStore.galleryItems.map(\.id))
        // Ne s'ouvre que s'il reste un autre opus à cocher.
        Task { sagaOffer = await offer.prepared(excluding: owned) }
    }

    // MARK: - Confirmation

    @ViewBuilder
    private var outcomeBanner: some View {
        if let outcome {
            SuggestionOutcomeBanner(outcome: outcome)
        }
    }

    // MARK: - Actions

    /// Une propriété typée, comme sur les fiches série et saison : un ternaire
    /// mêlant `nil` et une méthode isolée faisait renoncer le vérificateur de types.
    private var trailerAction: (() -> Void)? {
        guard detail?.trailerKey != nil else { return nil }
        return { openTrailer() }
    }

    private func openTrailer() {
        guard let key = detail?.trailerKey else { return }
        withAnimation(.easeOut(duration: 0.2)) { playingTrailer = key }
    }

    /// La question du jour, s'il y en a une. Une erreur ne se montre pas : la
    /// question attendra demain, la fiche n'a rien perdu.
    ///
    /// Seulement si l'on est encore en haut de la fiche : posé au-dessus de ce
    /// qu'on est en train de lire, le bloc ferait sauter le texte. Le serveur
    /// n'est pas appelé dans ce cas, et la question n'est pas perdue pour la
    /// journée.
    private func askDarker() async {
        guard scrollOffset > -Self.askDarkerScrollSlack,
              let question = try? await cineMatchClient.darkerQuestion(),
              scrollOffset > -Self.askDarkerScrollSlack
        else { return }
        withAnimation(Metrics.unfold) { darkerQuestion = question }
    }

    /// Le défilement toléré pour poser la question : un geste involontaire,
    /// pas une lecture.
    private static let askDarkerScrollSlack: CGFloat = 40

    private func loadDetail() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        let client = BackendDetailClient()
        do {
            detail = try await client.itemDetails(id: item.tmdbId, mediaType: item.mediaType)
            if awaitsSaga {
                awaitsSaga = false
                // Un « Vu » défait entre-temps ne demande plus rien.
                if currentStatus == .seen || pendingTarget == .seen { offerSagaIfAny() }
            }
        } catch is CancellationError {
            return
        } catch {
            // Le texte affiché est fixe ; on garde la cause pour le débogage.
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - Statut (miroir de LibraryStore)

private enum DetailStatus {
    case toWatch, seen, none
}
