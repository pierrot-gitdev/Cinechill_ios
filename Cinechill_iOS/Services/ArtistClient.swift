//
//  ArtistClient.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth

/// Ce qu'il faut pour ouvrir la page d'un artiste, d'où qu'on vienne : d'un
/// générique, on n'a que son nom et son portrait.
nonisolated struct CastPerson: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let profilePath: String?

    init(id: Int, name: String, profilePath: String?) {
        self.id = id
        self.name = name
        self.profilePath = profilePath
    }

    init(_ artist: HallArtist) {
        self.init(id: artist.id, name: artist.name, profilePath: artist.profilePath)
    }
}

nonisolated enum ArtistClientError: LocalizedError {
    case unavailable
    /// Il manque des films : un retrait de la galerie est passé entre-temps.
    case notEarned

    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "On n'arrive pas à joindre le serveur. Vérifie ta connexion internet.", bundle: .app)
        case .notEarned: String(localized: "Il te manque des films pour le remettre dans ton hall of fame.", bundle: .app)
        }
    }
}

/// Les acteurs et les réalisateurs, par le serveur : leur page, la recherche,
/// et le hall of fame.
nonisolated struct ArtistClient: Sendable {
    func page(id: Int) async throws -> ArtistPage {
        guard let url = await APIEndpoints.artist(id: id) else { throw ArtistClientError.unavailable }
        let data = try await send(URLRequest(backend: url))
        return try decode(ArtistPageDTO.self, data).page
    }

    func search(_ query: String) async throws -> [ArtistResult] {
        let data = try await post(APIEndpoints.searchArtists(), ["query": query])
        return try decode(ResultsDTO.self, data).results.map(\.result)
    }

    /// Le hall, et la réponse telle quelle : c'est elle que l'on garde.
    func hall() async throws -> (snapshot: HallSnapshot, data: Data) {
        let data = try await post(APIEndpoints.hallOfFame())
        return (try hall(from: data), data)
    }

    func hall(from data: Data) throws -> HallSnapshot {
        let answer = try decode(HallDTO.self, data)
        return HallSnapshot(
            entries: answer.entries.map(\.entry),
            near: answer.near.map { NearArtist(artist: $0.artist, titles: $0.countedTitles) },
            hidden: Set(answer.hidden),
            isPartial: answer.partial
        )
    }

    /// Fait refaire le compte de ces artistes au serveur : ils entrent ou
    /// sortent selon la galerie.
    func check(_ ids: [Int]) async throws -> (entries: [HallEntry], out: Set<Int>) {
        let data = try await post(APIEndpoints.updateHallOfFame(), ["personIds": ids, "action": "check"])
        let answer = try decode(CheckDTO.self, data)
        return (answer.entries.map(\.entry), Set(answer.out))
    }

    /// Leur entrée a été fêtée : un autre appareil ne la refête pas.
    func markCelebrated(_ ids: [Int]) async throws {
        _ = try await post(APIEndpoints.updateHallOfFame(), ["personIds": ids, "action": "celebrated"])
    }

    /// L'affiche de nouveau, après un retrait.
    func show(_ id: Int) async throws -> HallEntry {
        let data = try await post(APIEndpoints.updateHallOfFame(), ["personId": id, "action": "add"])
        return try decode(AddedDTO.self, data).entry.entry
    }

    func hide(_ id: Int) async throws {
        _ = try await post(APIEndpoints.updateHallOfFame(), ["personId": id, "action": "remove"])
    }

    /// Les titres qui comptent, artiste par artiste : ce qui manque à la
    /// recherche pour dire combien de films il reste à voir.
    func counts(_ ids: [Int]) async throws -> [Int: [CountedTitle]] {
        let data = try await post(APIEndpoints.artistCounts(), ["personIds": ids])
        return try decode(CountsDTO.self, data).artists.reduce(into: [:]) { $0[$1.id] = $1.countedTitles }
    }

    // MARK: - Le réseau

    private func post(_ url: URL?, _ body: [String: Any] = [:]) async throws -> Data {
        guard let url, let user = Auth.auth().currentUser else { throw ArtistClientError.unavailable }
        let token = try await user.getIDToken()
        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(request)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw ArtistClientError.unavailable
        }
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            let code = try? JSONDecoder().decode(FailureDTO.self, from: data).error
            throw code == "not_earned" ? ArtistClientError.notEarned : .unavailable
        }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw ArtistClientError.unavailable
        }
    }
}

// MARK: - DTO

private nonisolated struct FailureDTO: Decodable { let error: String }
private nonisolated struct HallDTO: Decodable {
    let entries: [PersonDTO]
    let near: [PersonDTO]
    let hidden: [Int]
    let partial: Bool
}
private nonisolated struct CheckDTO: Decodable {
    let entries: [PersonDTO]
    let out: [Int]
}
private nonisolated struct AddedDTO: Decodable { let entry: PersonDTO }
private nonisolated struct ResultsDTO: Decodable { let results: [PersonDTO] }
private nonisolated struct CountsDTO: Decodable { let artists: [PersonDTO] }

/// Une personne, avec ce que chaque route ajoute : le hall ses titres et ses
/// sorties, la recherche sa notoriété.
private nonisolated struct PersonDTO: Decodable {
    let id: Int
    let name: String
    let profilePath: String?
    let gender: Int?
    let role: String?
    let isNew: Bool?
    let titles: [CountedDTO]?
    let releases: [TitleDTO]?
    let popularity: Double?
    let knownFor: [TitleDTO]?

    enum CodingKeys: String, CodingKey {
        case id, name, gender, role, titles, releases, popularity
        case profilePath = "profile_path"
        case isNew = "is_new"
        case knownFor = "known_for"
    }

    nonisolated struct CountedDTO: Decodable {
        let mediaType: String
        let id: Int
        let seasons: Int

        enum CodingKeys: String, CodingKey {
            case id, seasons
            case mediaType = "media_type"
        }
    }

    var artist: HallArtist {
        HallArtist(
            id: id, name: name, profilePath: profilePath,
            role: role.flatMap(ArtistRole.init(rawValue:)) ?? .actor,
            isWoman: gender == 1
        )
    }

    var countedTitles: [CountedTitle] {
        (titles ?? []).compactMap { row in
            MediaType(rawValue: row.mediaType).map {
                CountedTitle(mediaType: $0, tmdbId: row.id, seasons: row.seasons)
            }
        }
    }

    var entry: HallEntry {
        HallEntry(
            artist: artist,
            isNew: isNew ?? false,
            titles: countedTitles,
            releases: (releases ?? []).map {
                ArtistRelease(item: $0.item, inTheaters: $0.kind != "streaming", isOut: $0.isOut ?? true)
            }
        )
    }

    var result: ArtistResult {
        ArtistResult(artist: artist, popularity: popularity ?? 0, knownFor: (knownFor ?? []).map(\.item))
    }
}

private nonisolated struct ArtistPageDTO: Decodable {
    let id: Int
    let name: String
    let profilePath: String?
    let gender: Int?
    let role: String
    let credits: [TitleDTO]

    enum CodingKeys: String, CodingKey {
        case id, name, gender, role, credits
        case profilePath = "profile_path"
    }

    var page: ArtistPage {
        ArtistPage(
            artist: HallArtist(
                id: id, name: name, profilePath: profilePath,
                role: ArtistRole(rawValue: role) ?? .actor, isWoman: gender == 1
            ),
            credits: credits.map { row in
                ArtistCredit(
                    item: row.item,
                    character: row.character,
                    standing: row.counted == true ? .counted : row.upcoming == true ? .upcoming : .other,
                    hasFrenchDate: row.hasFrenchDate ?? false,
                    inTheaters: row.kind != "streaming",
                    seasons: row.seasons ?? 0
                )
            }
        )
    }
}

/// Un titre, tel que le serveur l'écrit dans toutes ses listes.
private nonisolated struct TitleDTO: Decodable {
    let id: Int
    let mediaType: String
    let title: String?
    let overview: String?
    let posterPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let genreIds: [Int]?
    let releaseDate: String?
    // La page d'un artiste.
    let character: String?
    let counted: Bool?
    let upcoming: Bool?
    let hasFrenchDate: Bool?
    let seasons: Int?
    // Les sorties du hall.
    let kind: String?
    let isOut: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, overview, character, counted, upcoming, seasons, kind
        case mediaType = "media_type"
        case posterPath = "poster_path"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case genreIds = "genre_ids"
        case releaseDate = "release_date"
        case hasFrenchDate = "has_french_date"
        case isOut = "is_out"
    }

    var item: MediaItem {
        MediaItem(
            tmdbId: id,
            mediaType: MediaType(rawValue: mediaType) ?? .movie,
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
