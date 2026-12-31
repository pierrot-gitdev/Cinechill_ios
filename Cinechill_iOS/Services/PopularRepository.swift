//
//  PopularRepository.swift
//  Cinechill_iOS
//

import Foundation

protocol PopularPageFetching: Sendable {
    func popularPage(
        mediaType: MediaType,
        page: Int,
        genreID: Int?,
        providerIDs: [Int],
        fresh: Bool
    ) async throws -> TMDBPagedResults
}

/// Récupère les titres les mieux classés d'une catégorie, page par page, et les
/// garde en mémoire le temps de la session.
///
/// Le dépôt savait aussi charger 300 titres et les mélanger localement, pour une
/// pagination par 20 qui a disparu avec la barre de pagination. Ne restait qu'un
/// second cache, un second chemin de chargement et un mélange de Fisher–Yates
/// que plus personne n'appelait.
actor PopularRepository {
    private let maxItems = 300
    private let maxPages: Int

    /// `limit` : la taille demandée quand la liste a été chargée. Une liste
    /// filtrée par plateformes compte souvent moins de films que demandé ;
    /// jugée sur son seul nombre de films, elle n'était jamais servie du cache
    /// et repartait à chaque retour sur l'écran.
    private var topCache: [String: (items: [MediaItem], limit: Int, date: Date)] = [:]
    /// Au-delà, le classement a bougé : l'app reste ouverte des jours.
    private static let freshness: TimeInterval = 3 * 3600

    private let client: any PopularPageFetching

    init(client: any PopularPageFetching) {
        self.client = client
        self.maxPages = (maxItems + 19) / 20
    }

    /// - Parameter fresh: relit le serveur, sans rien reprendre de gardé.
    func loadPopularTop(
        for type: MediaType,
        limit: Int = 50,
        genreID: Int? = nil,
        providerIDs: [Int] = [],
        fresh: Bool = false
    ) async throws -> [MediaItem] {
        let normalizedProviderIDs = providerIDs.sorted()
        let key = topCacheKey(mediaType: type, genreID: genreID, providerIDs: normalizedProviderIDs)
        if !fresh, let hit = topCache[key], Date.now.timeIntervalSince(hit.date) < Self.freshness,
           hit.limit >= limit || hit.items.count >= limit {
            return Array(hit.items.prefix(limit))
        }

        var combined: [MediaItem] = []
        combined.reserveCapacity(maxItems)
        // Deux pages qui se recouvrent (le classement bouge entre deux appels)
        // donnaient deux fois le même film, et deux cellules au même identifiant.
        var seen = Set<Int>()

        let requiredPages = max(1, (limit + 19) / 20)
        let targetPages = min(maxPages, requiredPages + 1)

        // Les pages nécessaires partent ensemble et se lisent dans l'ordre.
        // Elles partaient une à une, 0,1 s d'écart en plus, du temps où l'app
        // appelait TMDB elle-même : l'accueil attendait trois allers-retours.
        // La page de secours (doublons, liste filtrée) ne part que si besoin.
        let client = client
        let fetch: @Sendable (Int) async throws -> TMDBPagedResults = { page in
            try await client.popularPage(
                mediaType: type,
                page: page,
                genreID: genreID,
                providerIDs: normalizedProviderIDs,
                fresh: fresh
            )
        }
        let firstPages = min(requiredPages, targetPages)
        let pages = try await withThrowingTaskGroup(of: (Int, TMDBPagedResults).self) { group in
            for page in 1 ... firstPages {
                group.addTask { (page, try await fetch(page)) }
            }
            var byPage: [Int: TMDBPagedResults] = [:]
            for try await (page, results) in group { byPage[page] = results }
            return byPage
        }

        var exhausted = false
        for page in 1 ... firstPages {
            guard let paged = pages[page] else { break }
            for row in paged.results where seen.insert(row.id).inserted {
                combined.append(MediaItem(tmdbListRow: row, mediaType: type))
                if combined.count >= limit { break }
            }
            if paged.results.isEmpty { exhausted = true }
            if exhausted || combined.count >= limit { break }
        }
        var page = firstPages
        while !exhausted, combined.count < limit, page < targetPages {
            page += 1
            let paged = try await fetch(page)
            for row in paged.results where seen.insert(row.id).inserted {
                combined.append(MediaItem(tmdbListRow: row, mediaType: type))
                if combined.count >= limit { break }
            }
            exhausted = paged.results.isEmpty
        }

        let top = Array(combined.prefix(limit))
        topCache[key] = (top, limit, .now)
        return top
    }

    private nonisolated func topCacheKey(mediaType: MediaType, genreID: Int?, providerIDs: [Int]) -> String {
        let providers = providerIDs.map(String.init).joined(separator: ",")
        let genre = genreID.map(String.init) ?? "none"
        return "\(mediaType.rawValue)|\(genre)|\(providers)"
    }
}
