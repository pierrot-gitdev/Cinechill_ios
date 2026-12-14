//
//  TitleSearchClient.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth

/// La recherche de films et de séries, par le serveur.
///
/// Un seul appel rend les deux formats : TMDB `/search/multi` les mêle déjà, et
/// passer de « Films » à « Séries » ne doit pas relancer de requête. La clé TMDB
/// reste côté serveur, comme pour toutes les autres listes.
protocol TitleSearching: Sendable {
    func searchTitles(_ query: String) async throws -> [MediaItem]
    /// Les titres d'un format qui passent les filtres, vingt par vingt, les
    /// plus connus d'abord. Avec une requête, seulement ceux qui la portent.
    func browse(_ type: MediaType, query: String?, filters: TitleFilters, page: Int) async throws -> TitleBrowsePage
}

/// Une page de titres filtrés.
nonisolated struct TitleBrowsePage: Sendable {
    let items: [MediaItem]
    let total: Int
    let hasMore: Bool
    /// Quand rien ne passe : ce que rendrait le retrait de chaque filtre.
    var relaxed: [RelaxedFilter] = []
}

nonisolated struct RelaxedFilter: Identifiable, Hashable, Sendable {
    let kind: SearchFilterKind
    let total: Int

    var id: SearchFilterKind { kind }
}

nonisolated struct BackendTitleSearchClient: TitleSearching, Sendable {
    func searchTitles(_ query: String) async throws -> [MediaItem] {
        let data = try await post(to: APIEndpoints.searchTitles(), body: ["query": query])
        return try JSONDecoder().decode(TitleSearchResponseDTO.self, from: data).results.map(\.mediaItem)
    }

    func browse(_ type: MediaType, query: String?, filters: TitleFilters, page: Int) async throws -> TitleBrowsePage {
        var body = filters.payload(for: type)
        body["format"] = type.rawValue
        body["page"] = page
        if let query, !query.isEmpty { body["query"] = query }
        let data = try await post(to: APIEndpoints.browseTitles(), body: body)
        let response = try JSONDecoder().decode(TitleBrowseResponseDTO.self, from: data)
        return TitleBrowsePage(
            items: response.results.map(\.mediaItem),
            total: response.total,
            hasMore: response.hasMore,
            relaxed: (response.relaxed ?? []).compactMap { entry in
                SearchFilterKind(rawValue: entry.name).map { RelaxedFilter(kind: $0, total: entry.total) }
            }
        )
    }

    private func post(to url: URL?, body: [String: Any]) async throws -> Data {
        guard BackendConfiguration.baseURL != nil, let url else {
            throw SocialError.missingBaseURL
        }
        guard let user = Auth.auth().currentUser else { throw SocialError.notAuthenticated }
        let token = try await user.getIDToken()

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if error is CancellationError { throw error }
            if let urlError = error as? URLError, urlError.code == .cancelled {
                throw CancellationError()
            }
            throw SocialError.transport(message: String(localized: "On n'arrive pas à joindre le serveur. Vérifie ta connexion internet.", bundle: .app))
        }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw SocialError.transport(message: String(localized: "Un souci de notre côté. Réessaie dans un instant.", bundle: .app))
        }
        return data
    }
}

// MARK: - DTO

/// Le format des rangées de l'accueil, que le serveur réutilise tel quel.
private nonisolated struct TitleSearchResponseDTO: Decodable {
    let results: [TitleRowDTO]
}

private nonisolated struct TitleBrowseResponseDTO: Decodable {
    let results: [TitleRowDTO]
    let total: Int
    let hasMore: Bool
    let relaxed: [Relaxed]?

    nonisolated struct Relaxed: Decodable {
        let name: String
        let total: Int
    }
}

private nonisolated struct TitleRowDTO: Decodable {
    let id: Int
    let title: String?
    let overview: String?
    let posterPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let genreIds: [Int]?
    let releaseDate: String?
    let mediaType: String?
    let seasonCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, title, overview
        case posterPath = "poster_path"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case genreIds = "genre_ids"
        case releaseDate = "release_date"
        case mediaType = "media_type"
        case seasonCount = "season_count"
    }

    var mediaItem: MediaItem {
        MediaItem(
            tmdbId: id,
            mediaType: mediaType == MediaType.tv.rawValue ? .tv : .movie,
            title: title ?? String(localized: "Sans titre", bundle: .app),
            posterPath: posterPath,
            overview: overview,
            voteAverage: voteAverage,
            voteCount: voteCount,
            genreIds: genreIds ?? [],
            releaseDate: releaseDate,
            seasonCount: seasonCount
        )
    }
}
