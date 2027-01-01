//
//  CineMatchClient.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth

/// Les erreurs propres à CinéMatch. Le reste passe par
/// `RecommendationClientError`, dont les messages valent aussi ici.
nonisolated enum CineMatchClientError: LocalizedError {
    /// 409 `no_candidates` : aucun film, même après tous les élargissements.
    /// Réessayer ne changerait rien ; seul le scénario peut le faire.
    case noCandidates
    /// La même chose, côté séries.
    case noSeriesCandidates

    var errorDescription: String? {
        switch self {
        // Le titre de l'écran dit déjà qu'il n'y a rien : le message dit
        // seulement quoi changer, et le bouton dessous l'ouvre.
        case .noCandidates, .noSeriesCandidates:
            return String(localized: "Essaie une autre durée ou d'autres plateformes.", bundle: .app)
        }
    }

    static func noCandidates(for format: MediaFormat) -> CineMatchClientError {
        format == .series ? .noSeriesCandidates : .noCandidates
    }
}

/// Le moteur de CinéMatch vit sur le serveur : l'app transmet le style, le
/// film de départ et la soirée, et affiche ce qui revient.
///
/// Chaque appel porte son format. Films et séries sont deux profils que le
/// serveur tient à part (galerie, exposition, historique), et leurs
/// identifiants TMDB se recoupent : un appel sans format parlerait de films.
///
/// `evening` : l'identifiant de la soirée en cours (`CineMatchViewModel`). Le
/// serveur y range chaque écran, ce qu'il montrait et ce qu'on y a touché :
/// c'est le journal dont le moteur apprend. `nil` hors d'une soirée (les
/// styles préparés depuis l'accueil).
protocol CineMatchFetching: Sendable {
    /// Les dix styles, du plus présent dans la galerie au moins présent.
    func styles(format: MediaFormat, evening: String?) async throws -> [CineMatchStyleTile]
    /// Six films d'un style. `page` passe aux six suivants ; `shownIDs`, les
    /// films déjà montrés, sont écartés quel que soit l'ordre du serveur.
    func starters(style: CineMatchStyle, page: Int, shownIDs: [Int],
                  format: MediaFormat, evening: String?) async throws -> CineMatchStarterPage
    /// Les films de la galerie proches de `anchorID`, et les retouches qui
    /// ont un sens pour lui. Pas de films quand choisir parmi eux ne
    /// changerait pas la proposition : l'écran se saute.
    func near(anchorID: Int, format: MediaFormat, evening: String?) async throws -> CineMatchNearPage
    /// « Tu veux retrouver quoi de Shrek ? », la question de « Un film
    /// comme… ». Vide quand le serveur n'a rien à proposer pour ce film :
    /// l'écran se saute.
    func recall(anchorID: Int, situation: CineMatchSituation, format: MediaFormat,
                evening: String?) async throws -> [CineMatchFacet]
    /// Les cinq, proches de `anchorID` (et de `secondID` ou des facettes
    /// `facets`, retouchés par `tweak`), ou d'après les coups de cœur sans film
    /// de départ. `likesAnchor` : « Un film comme… », le film de départ est
    /// choisi par recherche et la ressemblance passe avant le reste. Avec
    /// `replacing`, le serveur ne renvoie que les remplaçants des films
    /// marqués.
    func picks(situation: CineMatchSituation, anchorID: Int?, secondID: Int?, facets: [String],
               tweak: CineMatchTweak?, style: CineMatchStyle?, likesAnchor: Bool, format: MediaFormat,
               replacing: CineMatchReplacement?, evening: String?) async throws -> CineMatchFiveResponse
    /// `nil` quand aucun film ne correspond au scénario. `replacingSeen` : le
    /// film du jour qu'on vient de ranger en galerie (« Je l'ai déjà vu ») ;
    /// le serveur en tire alors un autre au lieu de resservir le même.
    func daily(situation: CineMatchSituation, format: MediaFormat, replacingSeen: Int?,
               evening: String?) async throws -> CineMatchFilm?
    func recordExposure(kind: CineMatchExposureKind, tmdbIDs: [Int], format: MediaFormat,
                        evening: String?) async throws
    func recordLaunch(tmdbID: Int, format: MediaFormat, evening: String?) async throws
    /// « Pas celui-là » : le refus d'un des cinq, noté dans sa séance, avec sa
    /// raison s'il y en a une.
    func recordPass(tmdbID: Int, reason: CineMatchRefusalReason?, format: MediaFormat,
                    evening: String?) async throws
    /// « Je le garde, en fait » : le refus est retiré.
    func recordUnpass(tmdbID: Int, format: MediaFormat, evening: String?) async throws
    /// « Choisir un autre film » : le lancement est retiré.
    func recordUnlaunch(tmdbID: Int, format: MediaFormat, evening: String?) async throws
    /// « À voir plus tard » : le film proposé est entré dans la watchlist. Ce
    /// n'est ni un refus ni un lancement.
    func recordLater(tmdbID: Int, format: MediaFormat, evening: String?) async throws
    /// Un synopsis ouvert ou une bande-annonce lancée depuis les cinq.
    func recordInterest(_ interest: CineMatchInterest, tmdbID: Int, format: MediaFormat,
                        evening: String?) async throws
    /// Le début d'une soirée, son abandon (et l'écran où il a eu lieu), ou
    /// « Aucun de ces films ne me tente ».
    func recordEvening(_ event: CineMatchEveningEvent, step: String?, format: MediaFormat,
                       evening: String) async throws
    /// La question « Lequel est le plus sombre ? » du jour, ou `nil` : déjà
    /// posée aujourd'hui, déjà apprise, ou pas deux films à comparer.
    func darkerQuestion() async throws -> CineMatchDarkerQuestion?
    /// La réponse : le film désigné, ou `nil` pour « Pareil ».
    func recordDarker(_ question: CineMatchDarkerQuestion, darkerID: Int?) async throws
}

nonisolated struct BackendCineMatchClient: CineMatchFetching, Sendable {
    /// Le serveur n'accepte pas plus de vingt films par écriture d'exposition.
    private static let exposureBatchLimit = 20

    func styles(format: MediaFormat, evening: String?) async throws -> [CineMatchStyleTile] {
        #if DEBUG
        if let fixture = DebugFixtures.cineMatchStyles(format: format) { return fixture }
        #endif
        let data = try await post(to: APIEndpoints.cineMatchStarters(), body: Self.adding(evening, to: [
            "format": format.rawValue,
        ]))
        return try decode(StylesResponseDTO.self, from: data).tiles
    }

    func starters(style: CineMatchStyle, page: Int, shownIDs: [Int],
                  format: MediaFormat, evening: String?) async throws -> CineMatchStarterPage {
        #if DEBUG
        if let fixture = DebugFixtures.cineMatchStarters(style: style, page: page, format: format) {
            return fixture
        }
        #endif
        var body: [String: Any] = [
            "format": format.rawValue,
            "style": style.rawValue,
            "page": page,
        ]
        if !shownIDs.isEmpty { body["shownIds"] = shownIDs }
        let data = try await post(to: APIEndpoints.cineMatchStarters(), body: Self.adding(evening, to: body))
        let decoded = try decode(StartersResponseDTO.self, from: data)
        return CineMatchStarterPage(
            // Le serveur renvoie le style demandé ; on garde le nôtre s'il en
            // parle autrement.
            style: CineMatchStyle(rawValue: decoded.style ?? "") ?? style,
            page: decoded.page ?? page,
            films: decoded.films.map(\.film),
            hasMore: decoded.hasMore ?? false,
            restarted: decoded.restarted ?? false
        )
    }

    func near(anchorID: Int, format: MediaFormat, evening: String?) async throws -> CineMatchNearPage {
        #if DEBUG
        if let fixture = DebugFixtures.cineMatchNear(anchorID: anchorID, format: format) { return fixture }
        #endif
        let data = try await post(to: APIEndpoints.cineMatchStarters(), body: Self.adding(evening, to: [
            "format": format.rawValue,
            "nearId": anchorID,
        ]))
        let decoded = try decode(NearResponseDTO.self, from: data)
        return CineMatchNearPage(
            anchorID: anchorID,
            films: (decoded.films ?? []).map(\.film),
            facets: (decoded.facets ?? []).compactMap(\.facet),
            // Une retouche que l'app ne connaît pas est laissée de côté.
            tweaks: (decoded.tweaks ?? []).compactMap(CineMatchTweak.init(rawValue:))
        )
    }

    func recall(anchorID: Int, situation: CineMatchSituation, format: MediaFormat,
                evening: String?) async throws -> [CineMatchFacet] {
        #if DEBUG
        if let fixture = DebugFixtures.cineMatchNear(anchorID: anchorID, format: format) { return fixture.facets }
        #endif
        let data = try await post(to: APIEndpoints.cineMatchStarters(), body: Self.adding(evening, to: [
            "format": format.rawValue,
            "nearId": anchorID,
            "mode": "like",
            "situation": Self.payload(for: situation),
        ]))
        return try decode(NearResponseDTO.self, from: data).facets?.compactMap(\.facet) ?? []
    }

    func picks(situation: CineMatchSituation, anchorID: Int?, secondID: Int?, facets: [String],
               tweak: CineMatchTweak?, style: CineMatchStyle?, likesAnchor: Bool, format: MediaFormat,
               replacing: CineMatchReplacement?, evening: String?) async throws -> CineMatchFiveResponse {
        var body: [String: Any] = [
            "situation": Self.payload(for: situation),
            "format": format.rawValue,
        ]
        if let anchorID { body["anchorId"] = anchorID }
        if let secondID { body["secondId"] = secondID }
        // Le parcours guidé n'en a qu'une ; « Un film comme… », plusieurs.
        if likesAnchor {
            if !facets.isEmpty { body["facets"] = facets }
        } else if !facets.isEmpty {
            body["facets"] = facets
        }
        if let tweak { body["tweak"] = tweak.rawValue }
        if let style { body["style"] = style.rawValue }
        if likesAnchor { body["mode"] = "like" }
        if let replacing {
            var replace: [String: Any] = [
                "keepIds": replacing.keepIDs,
                "seenIds": replacing.seenIDs,
                "refusedIds": replacing.refusedIDs,
            ]
            if let sessionID = replacing.sessionID { replace["sessionId"] = sessionID }
            if !replacing.reasons.isEmpty {
                replace["reasons"] = Dictionary(
                    uniqueKeysWithValues: replacing.reasons.map { (String($0.key), $0.value.rawValue) }
                )
            }
            body["replace"] = replace
        }
        let data: Data
        do {
            data = try await post(to: APIEndpoints.cineMatchPicks(), body: Self.adding(evening, to: body))
        } catch CineMatchClientError.noCandidates {
            throw CineMatchClientError.noCandidates(for: format)
        }
        let decoded = try decode(FiveResponseDTO.self, from: data)
        return CineMatchFiveResponse(
            films: decoded.films.map(\.film),
            widening: decoded.widened.map {
                CineMatchWidening(duration: $0.duration ?? false, platforms: $0.platforms ?? false)
            },
            distance: decoded.distant.map { CineMatchDistance(isFar: $0.far ?? true, elsewhere: $0.elsewhere ?? false) },
            sessionID: decoded.sessionId,
            dropped: decoded.dropped ?? []
        )
    }

    func daily(situation: CineMatchSituation, format: MediaFormat, replacingSeen: Int?,
               evening: String?) async throws -> CineMatchFilm? {
        var body: [String: Any] = [
            "situation": Self.payload(for: situation),
            "format": format.rawValue,
        ]
        if let replacingSeen { body["seenId"] = replacingSeen }
        let data = try await post(to: APIEndpoints.cineMatchDaily(), body: Self.adding(evening, to: body))
        return try decode(DailyResponseDTO.self, from: data).film?.film
    }

    func recordExposure(kind: CineMatchExposureKind, tmdbIDs: [Int], format: MediaFormat,
                        evening: String?) async throws {
        guard !tmdbIDs.isEmpty else { return }
        var start = 0
        while start < tmdbIDs.count {
            let end = min(start + Self.exposureBatchLimit, tmdbIDs.count)
            _ = try await post(to: APIEndpoints.cineMatchExposure(), body: Self.adding(evening, to: [
                "kind": kind.rawValue,
                "tmdbIds": Array(tmdbIDs[start..<end]),
                "format": format.rawValue,
            ]))
            start = end
        }
    }

    func recordLaunch(tmdbID: Int, format: MediaFormat, evening: String?) async throws {
        _ = try await post(to: APIEndpoints.sessionOutcome(), body: Self.adding(evening, to: [
            "kind": "launch", "tmdbId": tmdbID, "format": format.rawValue,
        ]))
    }

    func recordPass(tmdbID: Int, reason: CineMatchRefusalReason?, format: MediaFormat,
                    evening: String?) async throws {
        var body: [String: Any] = ["kind": "pass", "tmdbId": tmdbID, "format": format.rawValue]
        if let reason { body["reason"] = reason.rawValue }
        _ = try await post(to: APIEndpoints.sessionOutcome(), body: Self.adding(evening, to: body))
    }

    func recordUnpass(tmdbID: Int, format: MediaFormat, evening: String?) async throws {
        _ = try await post(to: APIEndpoints.sessionOutcome(), body: Self.adding(evening, to: [
            "kind": "unpass", "tmdbId": tmdbID, "format": format.rawValue,
        ]))
    }

    func recordUnlaunch(tmdbID: Int, format: MediaFormat, evening: String?) async throws {
        _ = try await post(to: APIEndpoints.sessionOutcome(), body: Self.adding(evening, to: [
            "kind": "unlaunch", "tmdbId": tmdbID, "format": format.rawValue,
        ]))
    }

    func recordLater(tmdbID: Int, format: MediaFormat, evening: String?) async throws {
        _ = try await post(to: APIEndpoints.sessionOutcome(), body: Self.adding(evening, to: [
            "kind": "later", "tmdbId": tmdbID, "format": format.rawValue,
        ]))
    }

    func recordInterest(_ interest: CineMatchInterest, tmdbID: Int, format: MediaFormat,
                        evening: String?) async throws {
        _ = try await post(to: APIEndpoints.sessionOutcome(), body: Self.adding(evening, to: [
            "kind": interest.rawValue, "tmdbId": tmdbID, "format": format.rawValue,
        ]))
    }

    func recordEvening(_ event: CineMatchEveningEvent, step: String?, format: MediaFormat,
                       evening: String) async throws {
        var body: [String: Any] = ["kind": event.rawValue, "format": format.rawValue]
        if let step { body["step"] = step }
        _ = try await post(to: APIEndpoints.sessionOutcome(), body: Self.adding(evening, to: body))
    }

    // MARK: - Corps de requête

    /// Le corps, avec l'identifiant de la soirée s'il y en a une.
    func darkerQuestion() async throws -> CineMatchDarkerQuestion? {
        #if DEBUG
        if DebugFixtures.mode != nil { return DebugFixtures.darkerQuestion }
        #endif
        let data = try await post(to: APIEndpoints.axisQuestion(), body: [:])
        let films = try decode(AxisQuestionResponseDTO.self, from: data).question?.films ?? []
        guard films.count == 2 else { return nil }
        return CineMatchDarkerQuestion(first: films[0].film, second: films[1].film)
    }

    func recordDarker(_ question: CineMatchDarkerQuestion, darkerID: Int?) async throws {
        #if DEBUG
        if DebugFixtures.mode != nil {
            try await Task.sleep(for: .milliseconds(400))
            return
        }
        #endif
        _ = try await post(to: APIEndpoints.axisAnswer(), body: [
            "axis": "dark",
            "a": question.first.id,
            "b": question.second.id,
            // `NSNull` et non l'absence de clé : le serveur distingue « Pareil »
            // d'une réponse mal formée.
            "darkerId": darkerID.map { $0 as Any } ?? NSNull(),
        ])
    }

    static func adding(_ evening: String?, to body: [String: Any]) -> [String: Any] {
        guard let evening else { return body }
        var out = body
        out["eveningId"] = evening
        return out
    }

    static func payload(for situation: CineMatchSituation) -> [String: Any] {
        var body: [String: Any] = [
            "company": situation.company.rawValue,
            "duration": situation.duration.rawValue,
            "platformIds": situation.platformIDs.sorted(),
            "watchRegion": WatchRegion.current,
            "engagement": situation.engagement.rawValue,
        ]
        if situation.includesRentals { body["includeRent"] = true }
        return body
    }

    // MARK: - Wire helpers

    /// Même mécanique que `BackendRecommendationClient.post`, qui est privée.
    /// Seul le 409 `no_candidates` reçoit ici son propre message : celui de
    /// `RecommendationClientError` parle de « critères », CinéMatch parle de la
    /// soirée.
    private func post(to url: URL?, body: [String: Any]) async throws -> Data {
        guard BackendConfiguration.baseURL != nil else {
            throw RecommendationClientError.missingBaseURL
        }
        guard let url else {
            throw RecommendationClientError.invalidURL
        }
        guard let user = Auth.auth().currentUser else {
            throw RecommendationClientError.notAuthenticated
        }
        let token: String
        do {
            token = try await user.getIDToken()
        } catch let error as NSError where error.domain == AuthErrors.domain
            && error.code == AuthErrorCode.networkError.rawValue {
            // Hors ligne, le jeton échoue avant la requête, avec une erreur de
            // Firebase : l'écran accusait notre serveur.
            throw RecommendationClientError.transport(message: error.localizedDescription)
        }

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.sendQueued(request)
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                throw CancellationError()
            }
            if error is CancellationError { throw error }
            throw RecommendationClientError.transport(message: error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw RecommendationClientError.httpStatus(code: -1, message: nil)
        }
        guard (200...299).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8)
            if http.statusCode == 409, message?.contains("no_candidates") == true {
                throw CineMatchClientError.noCandidates
            }
            throw RecommendationClientError.httpStatus(code: http.statusCode, message: message)
        }
        return data
    }

    /// Envoie la demande, et la remet dans la file quand elle est pleine.
    ///
    /// Le serveur fait un calcul à la fois par instance ; les autres demandes
    /// attendent leur tour. Au bout d'une dizaine de secondes, la file rend
    /// 429 sans avoir transmis la demande : la renvoyer ne compte rien deux
    /// fois. Le délai est tiré au hasard, pour que des demandes refusées
    /// ensemble ne reviennent pas toutes ensemble.
    private static func sendQueued(_ request: URLRequest) async throws -> (Data, URLResponse) {
        for attempt in 1...3 {
            let result = try await URLSession.shared.data(for: request)
            guard (result.1 as? HTTPURLResponse)?.statusCode == 429 else { return result }
            try await Task.sleep(for: .seconds(Double(attempt) * .random(in: 0.5...1.5)))
        }
        return try await URLSession.shared.data(for: request)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let body = String(data: data, encoding: .utf8) ?? "<body non lisible>"
            throw RecommendationClientError.decoding(message: "\(error) · Réponse: \(body)")
        }
    }
}

// MARK: - DTOs

private nonisolated struct GalleryFilmDTO: Decodable, Sendable {
    let id: Int
    let title: String?
    let posterPath: String?
    let releaseDate: String?
    let genreIds: [Int]?

    enum CodingKeys: String, CodingKey {
        case id, title
        case posterPath = "poster_path"
        case releaseDate = "release_date"
        case genreIds = "genre_ids"
    }

    var film: CineMatchGalleryFilm {
        CineMatchGalleryFilm(
            id: id,
            title: title ?? String(localized: "Sans titre", bundle: .app),
            posterPath: posterPath,
            releaseDate: releaseDate,
            genreIDs: genreIds ?? []
        )
    }
}

private nonisolated struct StyleTileDTO: Decodable, Sendable {
    let key: String
    let count: Int?
    let films: [GalleryFilmDTO]?
}

private nonisolated struct StylesResponseDTO: Decodable, Sendable {
    let styles: [StyleTileDTO]

    /// Un style que l'app ne connaît pas (ajouté au serveur après elle) est
    /// laissé de côté plutôt que de faire échouer l'écran.
    var tiles: [CineMatchStyleTile] {
        styles.compactMap { tile in
            CineMatchStyle(rawValue: tile.key).map {
                CineMatchStyleTile(style: $0, count: max(0, tile.count ?? 0), films: (tile.films ?? []).map(\.film))
            }
        }
    }
}

private nonisolated struct StartersResponseDTO: Decodable, Sendable {
    let style: String?
    let page: Int?
    let films: [GalleryFilmDTO]
    let hasMore: Bool?
    let restarted: Bool?
}

private nonisolated struct NearResponseDTO: Decodable, Sendable {
    let films: [GalleryFilmDTO]?
    let facets: [FacetDTO]?
    let tweaks: [String]?
}

private nonisolated struct FacetDTO: Decodable, Sendable {
    let key: String?
    let label: String?

    var facet: CineMatchFacet? {
        guard let key, let label, !key.isEmpty, !label.isEmpty else { return nil }
        return CineMatchFacet(key: key, label: label)
    }
}

private nonisolated struct RentOfferDTO: Decodable, Sendable {
    let providerId: Int
    let providerName: String?
    let logoPath: String?

    enum CodingKeys: String, CodingKey {
        case providerId = "provider_id"
        case providerName = "provider_name"
        case logoPath = "logo_path"
    }

    var shop: StreamingPlatform? {
        guard let providerName, !providerName.isEmpty else { return nil }
        return StreamingPlatform(id: String(providerId), providerID: providerId, name: providerName, logoPath: logoPath)
    }
}

private nonisolated struct FiveFilmDTO: Decodable, Sendable {
    let id: Int
    let title: String?
    let posterPath: String?
    let overview: String?
    let releaseDate: String?
    let genreIds: [Int]?
    let runtimeMinutes: Int?
    let providerIds: [Int]?
    /// Absent quand le film ne se loue nulle part, et pour une série.
    let rentOffers: [RentOfferDTO]?
    let trailerKey: String?
    /// `tv` pour une série ; absent pour un film.
    let mediaType: String?
    let seasonCount: Int?
    let episodeCount: Int?
    let status: String?
    let reason: ReasonDTO?
    let tone: String?

    enum CodingKeys: String, CodingKey {
        case id, title, overview, status, reason, tone
        case posterPath = "poster_path"
        case releaseDate = "release_date"
        case genreIds = "genre_ids"
        case runtimeMinutes = "runtime_minutes"
        case providerIds = "provider_ids"
        case rentOffers = "rent_offers"
        case trailerKey = "trailer_key"
        case mediaType = "media_type"
        case seasonCount = "season_count"
        case episodeCount = "episode_count"
    }

    var film: CineMatchFilm {
        let isSeries = mediaType == "tv"
        return CineMatchFilm(
            item: MediaItem(
                tmdbId: id,
                mediaType: isSeries ? .tv : .movie,
                title: title ?? String(localized: "Sans titre", bundle: .app),
                posterPath: posterPath,
                overview: overview,
                // Le contrat ne transporte ni note ni nombre de votes : la
                // carte n'affiche pas de note.
                voteAverage: nil,
                voteCount: nil,
                genreIds: genreIds ?? [],
                releaseDate: releaseDate,
                seasonCount: isSeries ? seasonCount : nil
            ),
            runtimeMinutes: runtimeMinutes,
            providerIDs: providerIds ?? [],
            rentalShops: (rentOffers ?? []).compactMap(\.shop),
            trailerKey: trailerKey,
            episodeCount: isSeries ? episodeCount : nil,
            status: isSeries ? status.flatMap(CineMatchSeriesStatus.init(rawValue:)) : nil,
            reason: reason?.reason,
            tone: tone.flatMap(CineMatchTone.init(rawValue:))
        )
    }
}

/// La raison telle que le serveur l'envoie. Une sorte inconnue, ou un texte
/// vide, ne donne pas de ligne.
private nonisolated struct ReasonDTO: Decodable, Sendable {
    let kind: String?
    let formule: String?
    let title: String?

    var reason: CineMatchReason? {
        switch kind {
        case "facet": formule.flatMap { $0.isEmpty ? nil : .facet($0) }
        case "shared": formule.flatMap { $0.isEmpty ? nil : .shared($0) }
        case "loved": title.flatMap { $0.isEmpty ? nil : .loved(title: $0) }
        default: nil
        }
    }
}

private nonisolated struct WidenedDTO: Decodable, Sendable {
    let duration: Bool?
    let platforms: Bool?
}

private nonisolated struct DistantDTO: Decodable, Sendable {
    let far: Bool?
    let elsewhere: Bool?
}

private nonisolated struct FiveResponseDTO: Decodable, Sendable {
    let films: [FiveFilmDTO]
    let widened: WidenedDTO?
    let distant: DistantDTO?
    let sessionId: String?
    let dropped: [Int]?
}

private nonisolated struct AxisQuestionDTO: Decodable, Sendable {
    let films: [GalleryFilmDTO]
}

private nonisolated struct AxisQuestionResponseDTO: Decodable, Sendable {
    let question: AxisQuestionDTO?
}

private nonisolated struct DailyResponseDTO: Decodable, Sendable {
    let film: FiveFilmDTO?
    let date: String?
}
