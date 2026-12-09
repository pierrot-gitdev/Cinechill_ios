//
//  PersonClient.swift
//  Cinechill_iOS
//

import Foundation

// MARK: - Les modèles

/// Un film ou une série où l'acteur a joué.
nonisolated struct PersonCredit: Identifiable, Hashable, Sendable {
    let item: MediaItem
    /// Le ou les personnages, réunis par le serveur (« Anna / Marie »).
    let character: String?

    var id: String { item.id }

    /// Pas encore sorti, ou sans date : on peut l'attendre, pas l'avoir vu.
    var isReleased: Bool {
        guard let date = item.releaseDate, date.count >= 4 else { return false }
        return date <= TVDate.today
    }
}

/// La filmographie d'un acteur : ses rôles, les plus récents en tête.
nonisolated struct PersonFilmography: Sendable {
    let id: Int
    let name: String
    let profilePath: String?
    let films: [PersonCredit]
    let series: [PersonCredit]

    var profileURL: URL? {
        guard let profilePath, !profilePath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w185\(profilePath)")
    }
}

/// Ce qu'il faut pour ouvrir la feuille d'un acteur, et qui la déclenche.
nonisolated struct CastPerson: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let profilePath: String?
}

// MARK: - Le client

/// Une seule erreur : une filmographie qui ne vient pas se dit en une phrase,
/// et ce qu'il y a à faire ne dépend pas de la cause.
nonisolated enum PersonClientError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        String(localized: "On n'a pas réussi à charger ses films.", bundle: .app)
    }
}

struct PersonClient: Sendable {
    func filmography(id: Int) async throws -> PersonFilmography {
        guard BackendConfiguration.baseURL != nil, let url = APIEndpoints.personCredits(id: id) else {
            throw PersonClientError.unavailable
        }
        var request = await URLRequest(backend: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if error is CancellationError { throw error }
            if let urlError = error as? URLError, urlError.code == .cancelled {
                throw CancellationError()
            }
            throw PersonClientError.unavailable
        }
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode),
              let dto = try? JSONDecoder().decode(PersonCreditsDTO.self, from: data) else {
            throw PersonClientError.unavailable
        }
        return dto.model
    }
}

// MARK: - DTOs

private struct PersonCreditDTO: Decodable {
    let mediaType: String
    let id: Int
    let title: String
    let overview: String?
    let posterPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let genreIds: [Int]?
    let releaseDate: String?
    let character: String?

    enum CodingKeys: String, CodingKey {
        case id, title, overview, character
        case mediaType = "media_type"
        case posterPath = "poster_path"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case genreIds = "genre_ids"
        case releaseDate = "release_date"
    }

    var model: PersonCredit? {
        guard let type = MediaType(rawValue: mediaType) else { return nil }
        return PersonCredit(
            item: MediaItem(
                tmdbId: id,
                mediaType: type,
                title: title,
                posterPath: posterPath,
                overview: overview,
                voteAverage: voteAverage,
                voteCount: voteCount,
                genreIds: genreIds ?? [],
                releaseDate: releaseDate
            ),
            character: character
        )
    }
}

private struct PersonCreditsDTO: Decodable {
    let id: Int
    let name: String
    let profilePath: String?
    let credits: [PersonCreditDTO]

    enum CodingKeys: String, CodingKey {
        case id, name, credits
        case profilePath = "profile_path"
    }

    var model: PersonFilmography {
        let all = credits.compactMap(\.model)
        return PersonFilmography(
            id: id,
            name: name,
            profilePath: profilePath,
            films: all.filter { $0.item.mediaType == .movie },
            series: all.filter { $0.item.mediaType == .tv }
        )
    }
}
