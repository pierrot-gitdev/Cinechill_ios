//
//  HomeRowsClient.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth

/// Les rangées personnalisées de l'accueil, telles que renvoyées par
/// `getHomeRows`. Un seul appel : le serveur a la galerie et le profil déclaré
/// en main, les découper en plusieurs requêtes paierait chaque fois la même
/// lecture.
nonisolated struct HomeRows: Sendable, Equatable {
    /// Films sortis en salle dans le pays de la personne sur les huit dernières semaines,
    /// ordonnés par correspondance avec vos goûts.
    let inTheaters: [MediaItem]
    /// Films en mouvement cette semaine, dans l'ordre du classement.
    let trending: [MediaItem]
    let becauseYouWatched: SeededRow?
    /// Les films et les séries pas encore vus des artistes de son hall of fame.
    let hallOfFame: [HallPick]

    static let empty = HomeRows(inTheaters: [], trending: [], becauseYouWatched: nil, hallOfFame: [])
}

/// Une rangée semée par un film de la galerie. Le titre de la graine est
/// affiché : la recommandation s'explique ainsi d'elle-même.
nonisolated struct SeededRow: Sendable, Equatable {
    let seedID: Int
    let seedTitle: String?
    let items: [MediaItem]
}

/// Un titre, et l'artiste du hall par qui il arrive.
nonisolated struct HallPick: Sendable, Equatable, Identifiable {
    let item: MediaItem
    let artistName: String

    var id: String { item.id }
}

/// Des rangées lues sur le disque, et si elles ont passé leur durée.
nonisolated struct KeptHomeRows: Sendable {
    let rows: HomeRows
    let isExpired: Bool
}

protocol HomeRowsFetching: Sendable {
    /// - Parameter force: ignore les rangées gardées (tirer pour rafraîchir).
    func fetchHomeRows(force: Bool) async throws -> HomeRows
    /// Les rangées gardées sur le disque pour ce compte et cette langue, même
    /// périmées, sans passer par le réseau.
    func keptHomeRows() async -> KeptHomeRows?
}

nonisolated struct BackendHomeRowsClient: HomeRowsFetching, Sendable {
    /// Les rangées se gardent trois heures d'une ouverture à l'autre : elles
    /// suivent la journée, et le serveur relit toute la galerie pour les
    /// composer. Une app rouverte dans l'heure redemandait la même réponse.
    private static let cache = DiskCache(name: "home_rows_2", defaultTTL: 3 * 3600)

    func fetchHomeRows(force: Bool) async throws -> HomeRows {
        guard BackendConfiguration.baseURL != nil else {
            throw HomeRowsClientError.missingBaseURL
        }
        guard let url = APIEndpoints.homeRows() else {
            throw HomeRowsClientError.invalidURL
        }
        guard let user = Auth.auth().currentUser else {
            throw HomeRowsClientError.notAuthenticated
        }
        let language = AppLanguage.current.tmdbTag
        let key = "\(user.uid)|\(language)|\(WatchRegion.current)"
        if !force, let kept = await Self.cache.read(for: key), !kept.isExpired,
           let rows = try? await Self.rows(from: kept.data) {
            return rows
        }
        let token = try await user.getIDToken()

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        // L'app déclare qu'elle sait ouvrir une série : sans cette marque, le
        // serveur sert des tendances de films seuls, que les versions
        // antérieures savent lire.
        request.httpBody = Data(#"{"series":true,"hall":true}"#.utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                throw CancellationError()
            }
            if error is CancellationError { throw error }
            throw HomeRowsClientError.transport(message: error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw HomeRowsClientError.httpStatus(code: code)
        }

        let rows = try await Self.rows(from: data)
        await Self.cache.store(data, for: key)
        return rows
    }

    func keptHomeRows() async -> KeptHomeRows? {
        guard let user = Auth.auth().currentUser else { return nil }
        let key = "\(user.uid)|\(AppLanguage.current.tmdbTag)|\(WatchRegion.current)"
        guard let kept = await Self.cache.read(for: key),
              let rows = try? await Self.rows(from: kept.data) else { return nil }
        return KeptHomeRows(rows: rows, isExpired: kept.isExpired)
    }

    /// Hors du fil principal : la réponse fait une vingtaine de kilo-octets,
    /// et arrive pendant que l'ouverture s'anime.
    @concurrent
    private static func rows(from data: Data) async throws -> HomeRows {
        let decoded = try JSONDecoder().decode(HomeRowsResponseDTO.self, from: data)
        return HomeRows(
            inTheaters: decoded.inTheaters.map(\.mediaItem),
            trending: decoded.trending.map(\.mediaItem),
            becauseYouWatched: decoded.becauseYouWatched.map { seeded in
                SeededRow(
                    seedID: seeded.seedID,
                    seedTitle: seeded.seedTitle,
                    items: seeded.items.map(\.mediaItem)
                )
            },
            hallOfFame: (decoded.hallOfFame ?? []).map {
                HallPick(item: $0.mediaItem, artistName: $0.artistName ?? "")
            }
        )
    }
}

enum HomeRowsClientError: LocalizedError {
    case missingBaseURL
    case invalidURL
    case notAuthenticated
    case transport(message: String)
    case httpStatus(code: Int)

    var errorDescription: String? {
        switch self {
        case .missingBaseURL:
            return String(localized: "URL backend absente. Définis BACKEND_BASE_HOST dans Project.xcconfig.", bundle: .app)
        case .invalidURL:
            return String(localized: "URL backend invalide.", bundle: .app)
        case .notAuthenticated:
            return String(localized: "On n'a pas pu ouvrir ta galerie. Réessaie dans un instant.", bundle: .app)
        case .transport(let message):
            return String(localized: "Erreur réseau : \(message)", bundle: .app)
        case .httpStatus(let code):
            return String(localized: "Erreur serveur (HTTP \(code)).", bundle: .app)
        }
    }
}

// MARK: - DTOs

nonisolated private struct HomeRowsResponseDTO: Decodable, Sendable {
    let inTheaters: [HomeRowItemDTO]
    let trending: [HomeRowItemDTO]
    let becauseYouWatched: SeededRowDTO?
    /// Absent d'un serveur antérieur.
    let hallOfFame: [HomeRowItemDTO]?

    enum CodingKeys: String, CodingKey {
        case inTheaters = "in_theaters"
        case trending
        case becauseYouWatched = "because_you_watched"
        case hallOfFame = "hall_of_fame"
    }
}

nonisolated private struct SeededRowDTO: Decodable, Sendable {
    let seedID: Int
    let seedTitle: String?
    let items: [HomeRowItemDTO]

    enum CodingKeys: String, CodingKey {
        case seedID = "seed_id"
        case seedTitle = "seed_title"
        case items
    }
}

nonisolated private struct HomeRowItemDTO: Decodable, Sendable {
    let id: Int
    let title: String?
    let overview: String?
    let posterPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let genreIds: [Int]?
    let releaseDate: String?
    /// Absent des anciennes réponses : tout ce qui n'est pas une série est un
    /// film.
    let mediaType: String?
    let seasonCount: Int?
    /// Seulement dans la rangée du hall of fame.
    let artistName: String?

    enum CodingKeys: String, CodingKey {
        case id, title, overview
        case posterPath = "poster_path"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case genreIds = "genre_ids"
        case releaseDate = "release_date"
        case mediaType = "media_type"
        case seasonCount = "season_count"
        case artistName = "artist_name"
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
