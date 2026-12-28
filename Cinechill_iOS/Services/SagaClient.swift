//
//  SagaClient.swift
//  Cinechill_iOS
//

import Foundation

/// Une seule erreur, et un seul message.
///
/// La feuille de saga n'est pas un écran dont on dépend : si la saga ne vient
/// pas, on ferme et le film balayé reste rangé. Distinguer un 404 d'une panne
/// réseau ne changerait rien à ce qu'il y a à faire.
enum SagaClientError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        // Le titre de l'écran dit déjà l'échec : le message dit ce qui reste
        // acquis.
        String(localized: "Le film que tu viens d'ajouter est dans ta galerie.", bundle: .app)
    }
}

protocol SagaFetching: Sendable {
    func saga(id: Int) async throws -> Saga
    /// Une saga introuvable manque à la réponse.
    func sagas(ids: [Int]) async throws -> [Saga]
}

nonisolated struct BackendSagaClient: SagaFetching, Sendable {
    func saga(id: Int) async throws -> Saga {
        let decoded: SagaDTO = try await load(APIEndpoints.collection(id: id))
        return decoded.saga
    }

    func sagas(ids: [Int]) async throws -> [Saga] {
        let decoded: SagasDTO = try await load(APIEndpoints.collections(ids: ids))
        return decoded.sagas.map(\.saga)
    }

    private func load<Answer: Decodable>(_ url: URL?) async throws -> Answer {
        guard let url else { throw SagaClientError.unavailable }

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
            throw SagaClientError.unavailable
        }
        guard let http = response as? HTTPURLResponse,
              (200 ... 299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(Answer.self, from: data) else {
            throw SagaClientError.unavailable
        }

        return decoded
    }
}

// MARK: - DTOs

private struct SagaDTO: Decodable, Sendable {
    let id: Int
    let name: String?
    let parts: [SagaPartDTO]

    var saga: Saga {
        Saga(id: id, name: name ?? "", parts: parts.map(\.sagaPart))
    }
}

private struct SagasDTO: Decodable, Sendable {
    let sagas: [SagaDTO]
}

private struct SagaPartDTO: Decodable, Sendable {
    let id: Int
    let title: String?
    let overview: String?
    let posterPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let genreIds: [Int]?
    let releaseDate: String?

    enum CodingKeys: String, CodingKey {
        case id, title, overview
        case posterPath = "poster_path"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case genreIds = "genre_ids"
        case releaseDate = "release_date"
    }

    var sagaPart: SagaPart {
        SagaPart(
            tmdbId: id,
            title: title ?? String(localized: "Sans titre", bundle: .app),
            posterPath: posterPath,
            overview: overview,
            voteAverage: voteAverage,
            voteCount: voteCount,
            genreIds: genreIds ?? [],
            releaseDate: releaseDate
        )
    }
}
