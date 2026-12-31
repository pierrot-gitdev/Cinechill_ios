//
//  HomeViewModel.swift
//  Cinechill_iOS
//

import Foundation

@Observable
@MainActor
final class HomeViewModel {
    private let repository: PopularRepository
    private let metadataClient: any HomeMetadataFetching
    private let rowsClient: any HomeRowsFetching

    var loading = false
    /// Tout est arrivé au moins une fois — c'est ce qui lève le spinner, pour
    /// qu'un rafraîchissement ultérieur ne rejette pas l'écran en chargement.
    private(set) var hasLoadedOnce = false
    var errorMessage: String?
    var popularItems: [MediaItem] = []
    var browseCategories: [HomeBrowseCategory] = []
    var browsePosterByGenreID: [Int: URL] = [:]
    var availablePlatforms: [StreamingPlatform] = []
    private(set) var bannedGenreIDs: Set<Int> = []
    private var isLoadingCovers = false

    /// Les trois rangées personnalisées, chargées en un appel.
    private(set) var rows = HomeRows.empty
    private var rawRows = HomeRows.empty

    /// Listes telles que renvoyées par le backend, avant exclusion des genres
    /// bannis — pour que changer ce réglage ne coûte pas un aller-retour réseau.
    private var rawPopularItems: [MediaItem] = []
    private var rawBrowseCategories: [HomeBrowseCategory] = []

    /// Les plateformes du dernier chargement de « populaire ».
    ///
    /// L'écran est préchargé pendant l'ouverture de l'app, puis la vue redemande la même liste
    /// en apparaissant : sans cette mémoire, chaque lancement payait un aller-retour pour un
    /// résultat déjà en main. Elle sert aussi quand on coche puis décoche une plateforme.
    private var loadedPopularProviderIDs: [Int]?
    private var hasFullPopular = false
    private var isLoadingMorePopular = false

    init(
        repository: PopularRepository,
        metadataClient: any HomeMetadataFetching,
        rowsClient: any HomeRowsFetching = BackendHomeRowsClient()
    ) {
        self.repository = repository
        self.metadataClient = metadataClient
        self.rowsClient = rowsClient
    }

    /// Le pays pour lequel l'écran a été chargé : les films en salle et le
    /// filtre par plateforme en dépendent.
    private(set) var loadedRegion: String?

    /// Le compte pour lequel l'écran a été chargé.
    private var accountID: String?

    /// Un autre compte s'est connecté : ce qui a été chargé pour le
    /// précédent repart, ses rangées personnalisées d'abord. Le répertoire
    /// des genres et des plateformes, lui, ne dépend de personne.
    func prepare(forAccount uid: String?) {
        guard uid != accountID else { return }
        let hadAccount = accountID != nil
        accountID = uid
        guard hadAccount else { return }
        cancelRowsRefresh()
        rows = .empty
        rawRows = .empty
        rawPopularItems = []
        popularItems = []
        loadedPopularProviderIDs = nil
        hasLoadedOnce = false
    }

    /// Le préchargement de l'ouverture et l'apparition de l'écran demandent tous deux le
    /// chargement ; il ne doit avoir lieu qu'une fois. `loading` couvre le cas où le
    /// préchargement est encore en vol, `hasLoadedOnce` celui où il a déjà abouti.
    func loadAllIfNeeded(preferredPlatformIDs: Set<String>) async {
        await loadAllIfNeeded(awaitingPlatforms: { preferredPlatformIDs })
    }

    /// Comme `loadAllIfNeeded(preferredPlatformIDs:)`, quand les plateformes
    /// déclarées ne sont pas encore arrivées : seul « populaire » les attend.
    func loadAllIfNeeded(awaitingPlatforms platforms: () async -> Set<String>) async {
        guard !hasLoadedOnce else { return }
        await loadAll(awaitingPlatforms: platforms)
    }

    /// Charge tout l'écran d'un bloc.
    ///
    /// Les rangées personnalisées et le socle partent ensemble mais
    /// n'arrivent pas à la même vitesse ; les afficher au fil de l'eau donnait
    /// un écran qui se remplissait par morceaux pendant une à deux secondes.
    /// `hasLoadedOnce` ne bascule qu'une fois tout arrivé.
    /// - Parameter force: redemande les rangées même si celles du disque sont
    ///   encore bonnes (tirer pour rafraîchir).
    func loadAll(preferredPlatformIDs: Set<String>, force: Bool = false) async {
        await loadAll(awaitingPlatforms: { preferredPlatformIDs }, force: force)
    }

    /// - Parameter platforms: les plateformes déclarées, que seul « populaire »
    ///   attend. À l'ouverture, l'app les attendait jusqu'à deux secondes avant
    ///   de demander quoi que ce soit, rangées et répertoire compris.
    func loadAll(awaitingPlatforms platforms: () async -> Set<String>, force: Bool = false) async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        let account = accountID
        let region = WatchRegion.current
        if loadedRegion != region { loadedPopularProviderIDs = nil }

        // Les rangées sont indépendantes du socle et partent en parallèle ;
        // « populaire » attend les plateformes, que seul le socle connaît.
        async let rowsTask: Void = loadRows(force: force)
        await loadHome()
        await refreshPopular(using: await platforms(), force: force)
        await rowsTask

        loading = false
        // Un autre compte s'est connecté pendant le chargement, dont la
        // demande a été écartée par `loading`. Ce qui vient d'arriver est à
        // l'ancien, « parce que tu as vu » compris : on repart pour le nouveau.
        guard accountID == account else {
            cancelRowsRefresh()
            rows = .empty
            rawRows = .empty
            rawPopularItems = []
            popularItems = []
            loadedPopularProviderIDs = nil
            await loadAll(awaitingPlatforms: platforms)
            return
        }
        loadedRegion = region
        hasLoadedOnce = true
        refreshedAt = .now
        // Le pays a changé pendant le chargement, dont la demande a été
        // écartée par `loading` : ce qui vient d'arriver est à l'ancien.
        if WatchRegion.current != region { await loadAll(awaitingPlatforms: platforms) }
    }

    /// Charge le socle de l'écran. La liste « populaire » n'est volontairement
    /// pas chargée ici : elle dépend des plateformes déclarées et appartient à
    /// `refreshPopular`, qui est appelé juste après — la charger deux fois était
    /// un aller-retour réseau gaspillé dès qu'une plateforme était déclarée.
    private func loadHome() async {
        errorMessage = nil
        do {
            async let genresTask = metadataClient.movieGenres()
            async let providersTask = metadataClient.movieProviders()

            let genres = try await genresTask
            rawBrowseCategories = genres.map { HomeBrowseCategory(id: $0.id, title: $0.name) }
            browseCategories = rawBrowseCategories.filter { !bannedGenreIDs.contains($0.id) }

            let providers = try await providersTask
            availablePlatforms = StreamingPlatform.curated(from: providers)
        } catch {
            if error is CancellationError { return }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            browseCategories = []
            availablePlatforms = []
        }
    }

    /// Les rangées personnalisées échouent sans faire échouer l'écran : le
    /// reste de l'accueil reste utilisable si le backend ne répond pas.
    ///
    /// Des rangées gardées s'affichent tout de suite, même passé leurs trois
    /// heures : l'écran attendait sinon la réponse du serveur, une à trois
    /// secondes, à presque chaque première ouverture de la journée. Les neuves
    /// les remplacent à leur arrivée. Tirer pour rafraîchir attend toujours le
    /// serveur.
    private func loadRows(force: Bool) async {
        if !force, let kept = await rowsClient.keptHomeRows() {
            applyRows(kept.rows)
            if kept.isExpired { refreshRowsInBackground() }
            return
        }
        guard let fetched = try? await rowsClient.fetchHomeRows(force: force) else { return }
        applyRows(fetched)
    }

    private func applyRows(_ fetched: HomeRows) {
        rawRows = fetched
        rows = filteringBannedGenres(fetched)
    }

    /// La relecture des rangées périmées, si elle est en cours.
    private var rowsRefresh: Task<Void, Never>?

    /// Relit les rangées sans faire attendre l'écran. Un échec garde les
    /// anciennes sans rien dire : elles valent mieux qu'un écran vide.
    private func refreshRowsInBackground() {
        guard rowsRefresh == nil else { return }
        let account = accountID
        let language = AppLanguage.current.tmdbTag
        let region = WatchRegion.current
        rowsRefresh = Task { [weak self, rowsClient] in
            let fresh = try? await rowsClient.fetchHomeRows(force: true)
            guard let self, !Task.isCancelled else { return }
            self.rowsRefresh = nil
            // Un autre compte, une autre langue, un autre pays : ces rangées ne sont plus
            // les siennes.
            guard let fresh, self.accountID == account,
                  AppLanguage.current.tmdbTag == language,
                  WatchRegion.current == region else { return }
            self.applyRows(fresh)
        }
    }

    private func cancelRowsRefresh() {
        rowsRefresh?.cancel()
        rowsRefresh = nil
    }

    /// Les plateformes passent comme pour « populaire » : la ligne « Mes
    /// plateformes » du genre promettait un filtre que la requête ne posait pas.
    func loadTopForCategory(_ category: HomeBrowseCategory, platformIDs: Set<String>) async throws -> [MediaItem] {
        let providerIDs = availablePlatforms
            .filter { platformIDs.contains($0.id) }
            .map(\.providerID)
            .sorted()
        let items = try await repository.loadPopularTop(
            for: .movie,
            limit: 50,
            genreID: category.id,
            providerIDs: providerIDs
        )
        return filteringBannedGenres(items)
    }

    /// Quand l'écran a été relu pour la dernière fois, et au bout de combien de
    /// temps il date. Les rangées du serveur se renouvellent toutes les trois heures.
    private var refreshedAt: Date?
    private static let freshness: TimeInterval = 3 * 3600

    /// Au retour dans l'app : ce qui est à l'écran a pu y rester trois jours.
    /// Rien ne bouge en attendant la réponse, et un échec garde l'ancien.
    func refreshIfStale(preferredPlatformIDs: Set<String>) async {
        guard hasLoadedOnce, !loading, let last = refreshedAt,
              Date.now.timeIntervalSince(last) > Self.freshness else { return }
        refreshedAt = .now
        refreshRowsInBackground()
        // Raté : le prochain retour réessaie.
        if await !refreshPopular(using: preferredPlatformIDs, force: true) { refreshedAt = last }
    }

    /// - Parameter force: relit la liste même si les plateformes n'ont pas
    ///   changé. Un échec garde alors celle qui est affichée.
    /// - Returns: faux si la lecture a échoué.
    @discardableResult
    func refreshPopular(using selectedPlatformIDs: Set<String>, force: Bool = false) async -> Bool {
        // Aucune plateforme déclarée ne veut pas dire « aucun résultat » :
        // la liste vide se traduit naturellement en « pas de filtre ».
        let providerIDs = availablePlatforms
            .filter { selectedPlatformIDs.contains($0.id) }
            .map(\.providerID)
            .sorted()
        let isSameFilter = providerIDs == loadedPopularProviderIDs
        guard !isSameFilter || force else { return true }

        do {
            rawPopularItems = try await repository.loadPopularTop(
                for: .movie,
                limit: Self.popularFirstLoad,
                genreID: nil,
                providerIDs: providerIDs,
                fresh: force
            )
            popularItems = filteringBannedGenres(rawPopularItems)
            loadedPopularProviderIDs = providerIDs
            hasFullPopular = false
            return true
        } catch {
            if error is CancellationError || (isSameFilter && !popularItems.isEmpty) { return false }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            rawPopularItems = []
            popularItems = []
            loadedPopularProviderIDs = nil
            return false
        }
    }

    /// Une page de TMDB : quatre affiches tiennent à l'écran, et la plupart des
    /// visites s'arrêtent là.
    private static let popularFirstLoad = 20
    private static let popularFullLoad = 50

    /// La suite de « Populaire », quand on approche du bout de la rangée. Les
    /// trois pages partaient d'office à chaque ouverture.
    ///
    /// Les premiers films restent les mêmes, dans le même ordre : la page déjà
    /// lue revient du disque. Un échec se retente au défilement suivant.
    func loadMorePopularIfNeeded(reaching item: MediaItem) async {
        guard !hasFullPopular, !isLoadingMorePopular,
              popularItems.suffix(5).contains(where: { $0.id == item.id }),
              let providerIDs = loadedPopularProviderIDs else { return }
        isLoadingMorePopular = true
        defer { isLoadingMorePopular = false }
        guard let items = try? await repository.loadPopularTop(
            for: .movie,
            limit: Self.popularFullLoad,
            genreID: nil,
            providerIDs: providerIDs
        ), providerIDs == loadedPopularProviderIDs else { return }
        let known = Set(rawPopularItems.map(\.id))
        rawPopularItems += items.filter { !known.contains($0.id) }
        popularItems = filteringBannedGenres(rawPopularItems)
        hasFullPopular = true
    }

    /// Applique les genres bannis déclarés dans les réglages. Les listes brutes
    /// sont conservées pour pouvoir défaire l'exclusion sans rappeler le réseau.
    func applyBannedGenres(_ ids: Set<Int>) {
        guard ids != bannedGenreIDs else { return }
        bannedGenreIDs = ids
        rows = filteringBannedGenres(rawRows)
        popularItems = filteringBannedGenres(rawPopularItems)
        browseCategories = rawBrowseCategories.filter { !ids.contains($0.id) }
    }

    /// Le serveur écarte déjà ces genres ; des rangées gardées d'avant un
    /// changement de réglage, non.
    private func filteringBannedGenres(_ rows: HomeRows) -> HomeRows {
        HomeRows(
            inTheaters: filteringBannedGenres(rows.inTheaters),
            trending: filteringBannedGenres(rows.trending),
            becauseYouWatched: rows.becauseYouWatched.map {
                SeededRow(seedID: $0.seedID, seedTitle: $0.seedTitle, items: filteringBannedGenres($0.items))
            },
            hallOfFame: rows.hallOfFame.filter { !filteringBannedGenres([$0.item]).isEmpty }
        )
    }

    func filteringBannedGenres(_ items: [MediaItem]) -> [MediaItem] {
        guard !bannedGenreIDs.isEmpty else { return items }
        return items.filter { item in
            !item.genreIds.contains(where: { bannedGenreIDs.contains($0) })
        }
    }

    func browsePosterURL(for genreID: Int) -> URL? {
        browsePosterByGenreID[genreID]
    }

    /// Les couvertures de « Parcourir », quand la rangée approche de l'écran.
    ///
    /// Elles partaient à chaque ouverture, genre par genre, dix-neuf requêtes
    /// pour une rangée tout en bas que l'on n'atteint pas toujours, et l'écran
    /// entier les attendait. Une seule requête désormais, gardée une semaine.
    /// Un échec laisse les cartes sans image et se retente au passage suivant.
    func loadBrowseCoversIfNeeded() async {
        guard browsePosterByGenreID.isEmpty, !isLoadingCovers else { return }
        isLoadingCovers = true
        defer { isLoadingCovers = false }
        guard let covers = try? await metadataClient.genreCovers() else { return }
        browsePosterByGenreID = covers.compactMapValues {
            URL(string: "https://image.tmdb.org/t/p/w185\($0)")
        }
    }
}
