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
final class WatchlistViewModel {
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

    var isTriaging = false
    /// Les lignes de « Ils partent bientôt » montrent « + 90 jours ».
    var isKeeping = false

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
    /// Le pays pour lequel ces fiches ont été lues.
    private var enrichedRegion = WatchRegion.current
    private var preferredProviderIDs: Set<Int> = []
    private var platformNames: [Int: String] = [:]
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
        platforms: [StreamingPlatform]
    ) async {
        prepare(entries: entries, preferredPlatformIDs: preferredPlatformIDs, platforms: platforms)
        guard needsEnrichment else { return }
        needsEnrichment = false
        await enrichMissing()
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
        platforms: [StreamingPlatform]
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
            && names == platformNames
        guard !unchanged || movedCountry else { return false }

        self.entries = entries
        self.preferredProviderIDs = preferred
        self.platformNames = names
        rebuild()
        needsEnrichment = true
        return true
    }

    /// Les jours restants, recomptés quand la date a changé : au retour dans
    /// l'app, ou à minuit si elle est restée ouverte.
    func refreshDay(now: Date = .now, calendar: Calendar = .current) {
        guard !calendar.isDate(now, inSameDayAs: today) else { return }
        today = now
        rebuild()
    }

    /// Ramène à la liste entière, en haut : le film annoncé par une
    /// notification ne doit pas être caché par « 1 h 30 ».
    func showList() {
        budget = .any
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

        let missing = entries.filter { !$0.isSeason && enrichment[$0.tmdbId] == nil }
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
        let missing = entries.filter { $0.isSeason && seasonEnrichment[$0.id] == nil }
        guard !missing.isEmpty else { return }

        var uncached: [WatchlistEntry] = []
        for entry in missing {
            if let cached = await seasonCache.read(for: seasonCacheKey(entry.id)), !cached.isExpired,
               let row = try? JSONDecoder().decode(SeasonEnrichment.self, from: cached.data) {
                seasonEnrichment[entry.id] = row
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
            for row in rows {
                let key = "tv-\(row.tvId)-s\(row.season)"
                seasonEnrichment[key] = row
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
                    nextAirDate: fresh?.nextAirDate ?? facts.nextAirDate,
                    episodes: positive(fresh?.episodes) ?? positive(facts.episodes)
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
                episodes: entry.isSeason ? positive(seasonEnrichment[entry.id]?.episodes) : nil
            )
        }

        let arrangement = WatchlistArranger(
            budget: budget,
            preferredProviderIDs: preferredProviderIDs,
            platformNames: platformNames,
            now: today
        ).arrange(items, rejected: rejectedTonight)

        groups = arrangement.groups
        tonight = arrangement.tonight
        tonightHasAlternative = arrangement.tonightHasAlternative
        hiddenByBudget = arrangement.hiddenByBudget
        // Tout a été écarté : on repart d'un tour neuf.
        if arrangement.restartsRound { rejectedTonight.removeAll() }
        // Le dernier film en partance a été gardé, vu ou retiré : le mode
        // n'a plus d'en-tête pour se refermer.
        if !groups.contains(where: { $0.kind == .leaving }) { isKeeping = false }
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
