//
//  WatchlistViewModel.swift
//  Cinechill_iOS
//

import Foundation

/// Ce que la watchlist a besoin du backend : le lot enrichi, rien d'autre.
protocol CandidateEnriching: Sendable {
    func enrichCandidates(_ candidates: [CandidateRow]) async throws -> [EnrichedCandidateRow]
}

extension BackendRecommendationClient: CandidateEnriching {}

@Observable
@MainActor
final class WatchlistViewModel: LibraryBrowsing {
    /// `enrichCandidates` plafonne à 60 films, mais chacun coûte plusieurs
    /// appels TMDB côté serveur : on reste bien en dessous du plafond.
    private static let enrichBatchSize = 25
    private static let enrichmentTTL: TimeInterval = 7 * 24 * 3600
    /// Une saison en cours de diffusion change de semaine en semaine : ce
    /// qu'on sait d'elle vieillit bien plus vite que la durée d'un film.
    private static let seasonEnrichmentTTL: TimeInterval = 12 * 3600
    /// Le plafond de `enrichSeasons`.
    private static let seasonBatchSize = 30

    var budget: TimeBudget = .any {
        didSet { rebuild() }
    }

    var axis: WatchlistAxis = .priority {
        didSet { rebuild() }
    }

    var filters = LibraryFilterSet() {
        didSet { if filters != oldValue { rebuild() } }
    }

    /// Affiches en grille plutôt qu'en rangées.
    var isGrid = false

    /// Le champ de recherche est ouvert.
    var isSearching = false {
        didSet { if isSearching != oldValue { rebuild() } }
    }

    var isSelecting = false {
        didSet { if isSelecting != oldValue { rebuild() } }
    }

    var selection: Set<String> = []

    /// Le jour d'où se comptent les jours restants. Fixé au rangement et non
    /// lu à chaque rendu : les groupes et les lignes racontent le même jour.
    private(set) var today = Date.now
    /// Change quand une notification ramène à la liste : la vue referme la
    /// fiche ouverte et remonte en haut.
    private(set) var listRequest = 0

    private(set) var items: [WatchlistItem] = []
    private(set) var groups: [WatchlistGroup] = []
    private(set) var tonight: TonightPick?
    /// Faux quand un seul film peut se lancer ce soir : « Autre chose » ne
    /// ferait que reproposer le même.
    private(set) var tonightHasAlternative = false
    private(set) var isEnriching = false
    /// Films écartés par le budget de temps — affiché pour que le filtre ne
    /// soit jamais silencieux.
    private(set) var hiddenByBudget = 0

    private var entries: [WatchlistEntry] = []
    /// Films seulement, par `tmdbId` : `enrichCandidates` lit des fiches de
    /// films, et une série qui y passerait rendrait la durée du film qui porte
    /// le même identifiant.
    private var enrichment: [Int: EnrichedCandidateRow] = [:]
    /// Saisons seulement, par identifiant de bibliothèque.
    private var seasonEnrichment: [String: SeasonEnrichment] = [:]
    /// Celles d'un jour passé, à relire : un épisode a pu sortir cette nuit.
    /// Elles restent affichées en attendant la réponse.
    private var staleSeasons: Set<String> = []
    /// Le pays pour lequel ces fiches ont été lues.
    private var enrichedRegion = WatchRegion.current
    private var preferredProviderIDs: Set<Int> = []
    private var platformNames: [Int: String] = [:]
    private var platforms: [StreamingPlatform] = []
    private var genreNames: [Int: String] = [:]
    /// La langue des titres de groupes déjà écrits.
    private var language = AppLanguage.current
    private var facts: [String: LibraryFacts] = [:]
    private var rejectedTonight: Set<String> = []

    private let client: any CandidateEnriching
    private let seasonClient: any SeasonEnriching
    private let cache = DiskCache(
        name: "watchlist_enrich",
        defaultTTL: WatchlistViewModel.enrichmentTTL
    )
    private let seasonCache = DiskCache(
        name: "watchlist_seasons",
        defaultTTL: WatchlistViewModel.seasonEnrichmentTTL
    )

    init(
        client: any CandidateEnriching = BackendRecommendationClient(),
        seasonClient: any SeasonEnriching = SeasonEnrichClient()
    ) {
        self.client = client
        self.seasonClient = seasonClient
    }

    // MARK: - Entrées

    /// La liste a bougé depuis le dernier enrichissement. L'onglet caché range
    /// ce qu'il reçoit et attend d'être à l'écran pour demander la suite.
    private var needsEnrichment = false

    func update(
        entries: [WatchlistEntry],
        preferredPlatformIDs: Set<String>,
        platforms: [StreamingPlatform],
        genreNames: [Int: String]
    ) async {
        prepare(
            entries: entries, preferredPlatformIDs: preferredPlatformIDs,
            platforms: platforms, genreNames: genreNames
        )
        guard needsEnrichment else { return }
        // Un passage à la fois : les plateformes et la liste arrivent l'une
        // après l'autre, et chacune redemandait les mêmes films. Tenu par le
        // modèle, pour qu'un écran qui se ferme ne l'arrête pas.
        if enrichTask == nil {
            enrichTask = Task {
                await enrich()
                enrichTask = nil
            }
        }
        await enrichTask?.value
    }

    private var enrichTask: Task<Void, Never>?

    private func enrich() async {
        // La liste a pu bouger pendant la lecture : on repasse sur la nouvelle.
        while needsEnrichment {
            needsEnrichment = false
            await enrichMissing()
        }
        // Une coupure laissait des films sans plateforme jusqu'au prochain
        // lancement : on redemandera au prochain retour sur la liste.
        needsEnrichment = !missingSeasons.isEmpty || !missingFilms.isEmpty
    }

    private var missingFilms: [WatchlistEntry] {
        entries.filter { !$0.isSeason && enrichment[$0.tmdbId] == nil }
    }

    private var missingSeasons: [WatchlistEntry] {
        entries.filter { $0.isSeason && (seasonEnrichment[$0.id] == nil || staleSeasons.contains($0.id)) }
    }

    /// La partie immédiate de `update` : ranger ce qu'on sait déjà. Appelée
    /// aussi à l'apparition de la vue, pour que la première image soit déjà la
    /// liste rangée et non une liste vide qui se remplit.
    ///
    /// - Returns: `false` si rien n'a changé.
    @discardableResult
    func prepare(
        entries: [WatchlistEntry],
        preferredPlatformIDs: Set<String>,
        platforms: [StreamingPlatform],
        genreNames: [Int: String]
    ) -> Bool {
        // Un autre pays : durées et plateformes sont à relire.
        let movedCountry = enrichedRegion != WatchRegion.current
        if movedCountry {
            enrichedRegion = WatchRegion.current
            enrichment = [:]
            seasonEnrichment = [:]
        }
        // Les identifiants de plateformes préférées sont déjà les identifiants
        // TMDB, stockés en chaînes (voir `StreamingPlatform.curated`).
        let preferred = Set(preferredPlatformIDs.compactMap(Int.init))
        let names = Dictionary(
            platforms.map { ($0.providerID, $0.name) },
            uniquingKeysWith: { first, _ in first }
        )

        let unchanged = entries == self.entries
            && preferred == preferredProviderIDs
            && platforms == self.platforms
            && genreNames == self.genreNames
            && language == AppLanguage.current
        guard !unchanged || movedCountry else { return false }

        self.entries = entries
        self.preferredProviderIDs = preferred
        self.platformNames = names
        self.platforms = platforms
        self.genreNames = genreNames
        language = AppLanguage.current
        // Ce qui a quitté la liste pendant un tri n'est plus sélectionné.
        selection.formIntersection(entries.map(\.id))
        rebuild()
        needsEnrichment = true
        return true
    }

    /// Les jours restants, recomptés quand la date a changé : au retour dans
    /// l'app, ou à minuit si elle est restée ouverte.
    func refreshDay(now: Date = .now, calendar: Calendar = .current) {
        guard !calendar.isDate(now, inSameDayAs: today) else { return }
        today = now
        staleSeasons = Set(seasonEnrichment.keys)
        needsEnrichment = true
        rebuild()
    }

    /// Ramène à la liste entière, en haut : le film annoncé par une
    /// notification ne doit pas être caché par « 1 h 30 » ni par un filtre.
    func showList() {
        clearFilters()
        stopSearching()
        stopSelecting()
        axis = .priority
        listRequest += 1
    }

    /// Écarte la proposition courante et en calcule une autre. Le film écarté
    /// n'est pas retiré de la watchlist — il repassera au prochain tour.
    func rejectTonight() {
        guard let current = tonight else { return }
        rejectedTonight.insert(current.item.id)
        rebuild()
    }

    // MARK: - Enrichissement

    private func enrichMissing() async {
        await enrichMissingSeasons()

        let region = enrichedRegion
        let missing = missingFilms
        guard !missing.isEmpty else { return }

        // Le cache est tenu film par film, pas par liste : ajouter un titre ne
        // doit pas obliger à réinterroger les vingt-neuf autres.
        var uncached: [WatchlistEntry] = []
        for entry in missing {
            if let row = await cachedEnrichment(id: entry.tmdbId) {
                enrichment[entry.tmdbId] = row
            } else {
                uncached.append(entry)
            }
        }
        rebuild()
        guard !uncached.isEmpty else { return }

        isEnriching = true
        defer { isEnriching = false }

        for chunk in uncached.chunked(into: Self.enrichBatchSize) {
            guard let rows = try? await client.enrichCandidates(chunk.map(\.candidateRow)) else {
                continue
            }
            // Le pays a changé en route : cette réponse est celle de l'ancien.
            guard region == enrichedRegion else { return }
            for row in rows {
                enrichment[row.id] = row
                await store(row)
            }
            // Affichage progressif : chaque lot enrichit l'écran déjà visible.
            rebuild()
        }
    }

    private func cachedEnrichment(id: Int) async -> EnrichedCandidateRow? {
        guard let cached = await cache.read(for: cacheKey(id)), !cached.isExpired else { return nil }
        return try? JSONDecoder().decode(EnrichedCandidateRow.self, from: cached.data)
    }

    private func store(_ row: EnrichedCandidateRow) async {
        guard let data = try? JSONEncoder().encode(row) else { return }
        await cache.store(data, for: cacheKey(row.id))
    }

    /// La langue en fait partie : la bande-annonce et le synopsis restaient
    /// dans l'ancienne langue jusqu'à l'expiration du cache.
    private func cacheKey(_ id: Int) -> String { "enrich-\(id)-\(AppLanguage.current.tmdbTag)-\(WatchRegion.current)" }

    private func seasonCacheKey(_ id: String) -> String { "\(id)-\(WatchRegion.current)" }

    /// Les saisons, par leur propre point d'accès et leur propre cache. Même
    /// affichage progressif que les films : chaque lot enrichit l'écran visible.
    private func enrichMissingSeasons() async {
        let region = enrichedRegion
        let missing = missingSeasons
        guard !missing.isEmpty else { return }

        var uncached: [WatchlistEntry] = []
        for entry in missing {
            if let cached = await seasonCache.read(for: seasonCacheKey(entry.id)), !cached.isExpired,
               let row = try? JSONDecoder().decode(SeasonEnrichment.self, from: cached.data),
               // Lue avant la sortie de l'épisode qu'elle annonce : périmée.
               (row.nextAirDate ?? "9999") > TVDate.today {
                seasonEnrichment[entry.id] = row
                staleSeasons.remove(entry.id)
            } else {
                uncached.append(entry)
            }
        }
        rebuild()
        guard !uncached.isEmpty else { return }

        isEnriching = true
        defer { isEnriching = false }

        for chunk in uncached.chunked(into: Self.seasonBatchSize) {
            let wanted = chunk.compactMap { entry in
                entry.seasonFacts.map { (tvId: entry.tmdbId, season: $0.season) }
            }
            guard let rows = try? await seasonClient.enrich(wanted) else { continue }
            guard region == enrichedRegion else { return }
            for row in rows {
                let key = "tv-\(row.tvId)-s\(row.season)"
                seasonEnrichment[key] = row
                staleSeasons.remove(key)
                if let data = try? JSONEncoder().encode(row) {
                    await seasonCache.store(data, for: seasonCacheKey(key))
                }
            }
            rebuild()
        }
    }

    // MARK: - Composition

    /// Zéro épisode n'est pas un nombre connu.
    private func positive(_ value: Int?) -> Int? {
        value.flatMap { $0 > 0 ? $0 : nil }
    }

    private func rebuild() {
        items = entries.map { entry in
            if let facts = entry.seasonFacts {
                // Ce qu'on a rafraîchi passe devant ce qui a été rangé : la
                // saison a pu sortir un épisode depuis.
                let fresh = seasonEnrichment[entry.id]
                return WatchlistItem(
                    entry: entry,
                    runtimeMinutes: fresh?.episodeRuntime ?? facts.episodeRuntime,
                    providerIDs: fresh?.providerIds ?? facts.providerIds,
                    trailerKey: fresh?.trailerKey,
                    airedEpisodes: fresh?.airedEpisodes ?? facts.airedEpisodes,
                    // La date et le nombre d'épisodes sortis viennent de la même lecture.
                    nextAirDate: fresh.map(\.nextAirDate) ?? facts.nextAirDate,
                    episodes: positive(fresh?.episodes) ?? positive(facts.episodes),
                    knowsProviders: fresh != nil || !facts.providerIds.isEmpty
                )
            }
            let enriched = enrichment[entry.tmdbId]
            return WatchlistItem(
                entry: entry,
                runtimeMinutes: enriched?.runtimeMinutes,
                providerIDs: enriched?.providerIDs ?? [],
                trailerKey: enriched?.trailerKey,
                // Une saison rangée sans ses informations : celles rafraîchies
                // depuis peuvent porter le nombre d'épisodes.
                episodes: entry.isSeason ? positive(seasonEnrichment[entry.id]?.episodes) : nil,
                knowsProviders: enriched != nil
            )
        }

        facts = Dictionary(items.map { ($0.id, makeFacts(of: $0)) }, uniquingKeysWith: { first, _ in first })
        let shown = items.filter { matches($0) }

        let arrangement = WatchlistArranger(
            budget: budget,
            preferredProviderIDs: preferredProviderIDs,
            platformNames: platformNames,
            genreNames: genreNames,
            axis: axis,
            chosenGenres: filters.genres(),
            now: today
        ).arrange(shown, rejected: rejectedTonight, promotesTonight: !isSearching && !isSelecting)

        groups = arrangement.groups
        tonight = arrangement.tonight
        tonightHasAlternative = arrangement.tonightHasAlternative
        hiddenByBudget = arrangement.hiddenByBudget
        // Tout a été écarté : on repart d'un tour neuf.
        if arrangement.restartsRound { rejectedTonight.removeAll() }
        matchCount = shown.count - hiddenByBudget
    }

    // MARK: - Filtres

    private(set) var matchCount = 0

    var selectableIDs: [String] { groups.flatMap(\.items).map(\.id) }

    var isFiltered: Bool { !filters.active.isEmpty || budget != .any }

    func clearFilters() {
        budget = .any
        filters.clear()
    }

    private func makeFacts(of item: WatchlistItem) -> LibraryFacts {
        var facts = LibraryFacts(title: item.entry.title)
        facts.isSeries = item.entry.isSeason
        facts.isOnMyPlatforms = item.isAvailable(on: preferredProviderIDs)
        facts.isFromFriend = item.entry.isRecommended
        facts.isToRewatch = item.entry.isRewatch
        facts.genreIDs = item.entry.genreIds
        facts.platformIDs = item.providerIDs
        return facts
    }

    private func matches(_ item: WatchlistItem, ignoring ignored: LibraryFilter? = nil) -> Bool {
        facts[item.id].map { filters.matches($0, ignoring: ignored) } ?? false
    }

    var axisLabel: String { axis.label }

    var axisOptions: [LibraryOption] {
        WatchlistAxis.allCases.map { value in
            LibraryOption(id: value.id, title: value.label, isOn: value == axis) { [weak self] in
                self?.axis = value
            }
        }
    }

    var budgetOptions: [LibraryOption] {
        TimeBudget.allCases.map { value in
            LibraryOption(id: value.id, title: value.label, isOn: value == budget) { [weak self] in
                self?.budget = value
            }
        }
    }

    var quickOptions: [LibraryOption] {
        quickFilters.compactMap { filter, title in
            let count = items.filter { item in
                facts[item.id]?.satisfies(filter) == true
                    && matches(item, ignoring: filter) && fitsBudget(item)
            }.count
            guard count > 0 || filters.contains(filter) else { return nil }
            return option(filter, title, count: count)
        }
    }

    private var quickFilters: [(LibraryFilter, String)] {
        [
            (.onMyPlatforms, String(localized: "Sur mes plateformes", bundle: .app)),
            (.films, String(localized: "Films", bundle: .app)),
            (.series, String(localized: "Séries", bundle: .app)),
            (.fromFriends, String(localized: "De mes amis", bundle: .app)),
            (.toRewatch, String(localized: "À revoir", bundle: .app)),
        ]
    }

    private func fitsBudget(_ item: WatchlistItem) -> Bool {
        guard let limit = budget.maxMinutes, let runtime = item.runtimeMinutes else { return true }
        return runtime <= limit
    }

    var activeOptions: [LibraryOption] {
        var options = filters.active.compactMap { filter -> LibraryOption? in
            switch filter {
            case .genre(let id):
                option(filter, genreNames[id] ?? String(localized: "Genre \(id)", bundle: .app))
            case .platform(let id): option(filter, platformNames[id] ?? "")
            default: nil
            }
        }
        if budget != .any {
            options.insert(LibraryOption(
                id: "budget", title: String(localized: "\(budget.label) maximum", bundle: .app), isOn: true
            ) { [weak self] in
                self?.budget = .any
            }, at: 0)
        }
        return options
    }

    var filterSections: [LibraryFilterSection] {
        let present = facts.values
        let quick = quickFilters
            .filter { filter, _ in filters.contains(filter) || present.contains { $0.satisfies(filter) } }
            .map { filter, title in option(filter, title) }
        let genres = Set(present.flatMap(\.genreIDs)).union(filters.genres())
            .compactMap { id in genreNames[id].map { (id: id, name: $0) } }
            .sorted { $0.name < $1.name }
            .map { option(.genre($0.id), $0.name) }
        let providers = Set(present.flatMap(\.platformIDs))
        let listed = platforms
            .filter { providers.contains($0.providerID) || filters.contains(.platform($0.providerID)) }
            .map { option(.platform($0.providerID), $0.name, logoURL: $0.logoURL) }
        return [
            LibraryFilterSection(title: String(localized: "Montrer", bundle: .app), options: quick),
            LibraryFilterSection(title: String(localized: "Durée maximum", bundle: .app), options: budgetOptions),
            LibraryFilterSection(title: String(localized: "Genre", bundle: .app), options: genres),
            LibraryFilterSection(title: String(localized: "Plateforme", bundle: .app), options: listed),
        ].filter { !$0.options.isEmpty }
    }
}

// MARK: - Passerelles

extension WatchlistEntry {
    /// Le schéma qu'attend `enrichCandidates`. `voteCount`, `popularity` et
    /// `originCountry` ne sont pas stockés côté watchlist et ne servent pas à
    /// l'enrichissement — seul l'identifiant compte réellement.
    var candidateRow: CandidateRow {
        CandidateRow(
            id: tmdbId,
            title: title,
            overview: overview,
            posterPath: posterPath,
            voteAverage: voteAverage,
            voteCount: nil,
            popularity: nil,
            genreIds: genreIds,
            releaseDate: releaseDate,
            originCountry: []
        )
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}
