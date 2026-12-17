//
//  ShareClient.swift
//  CinechillShare
//

import Foundation
import FirebaseAuth
import FirebaseCore

// MARK: - La session

/// La connexion Firebase de l'extension : celle de l'app, lue dans le
/// trousseau partagé. Voir `SharedAuth` côté app pour la migration.
nonisolated enum ShareSession {
    /// Identique à `SharedAuth.accessGroup` dans l'app.
    static let accessGroup = "S9Y623749M.com.devpierre.Cinechill-iOS.shared"

    /// Le processus de l'extension peut servir plusieurs partages de suite :
    /// on ne configure Firebase qu'une fois.
    static func configure() {
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        try? Auth.auth().useUserAccessGroup(accessGroup)
    }

    static var isSignedIn: Bool { Auth.auth().currentUser != nil }

    static func idToken() async throws -> String {
        guard let user = Auth.auth().currentUser else { throw ShareFailure.signedOut }
        return try await user.getIDToken()
    }
}

// MARK: - La langue

/// La langue choisie dans les réglages de l'app, que l'app recopie dans le
/// groupe partagé (`AppLanguage.apply`). Sans choix enregistré, celle de
/// l'appareil, comme dans l'app.
nonisolated enum ShareLanguage {
    static let appGroup = "group.com.devpierre.Cinechill-iOS"
    static let storageKey = "app.language"

    static var isFrench: Bool {
        if let stored = UserDefaults(suiteName: appGroup)?.string(forKey: storageKey) {
            return stored == "french"
        }
        return Locale.preferredLanguages.first?.hasPrefix("fr") == true
    }

    static var localeIdentifier: String { isFrench ? "fr" : "en" }
    static var tmdbTag: String { isFrench ? "fr-FR" : "en-US" }
}

#if SHARE_EXTENSION
// Dans l'app, `Bundle.app` vient d'`AppLanguage.swift`. Ces fichiers sont
// compilés dans les deux cibles : la feuille sert aussi au lien collé.
nonisolated extension Bundle {
    /// Le même rôle que `Bundle.app` dans l'app : le catalogue de la langue
    /// choisie, pas celle du système.
    static var app: Bundle {
        guard let path = Bundle.main.path(forResource: ShareLanguage.localeIdentifier, ofType: "lproj"),
              let bundle = Bundle(path: path)
        else { return .main }
        return bundle
    }
}
#endif

// MARK: - Le lien TikTok

/// Les liens qu'on sait lire : TikTok seulement depuis le 10 décembre 2026
/// (décision de Pierre). Sa page publique porte la transcription et le texte
/// posé sur la vidéo ; Instagram ne donne rien sans compte connecté. Le
/// serveur refait le même contrôle : celui-ci évite seulement un aller-retour
/// pour dire non.
nonisolated enum TikTokLink {
    /// Le lien en https s'il mène à TikTok, nil sinon. Un lien tapé sans
    /// préfixe (« vm.tiktok.com/… ») arrive en http par le détecteur de liens.
    static func normalized(_ url: URL) -> URL? {
        guard let host = url.host()?.lowercased(),
              host == "tiktok.com" || host.hasSuffix(".tiktok.com"),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(components.scheme?.lowercased() ?? "")
        else { return nil }
        components.scheme = "https"
        return components.url
    }
}

// MARK: - L'analyse

/// Ce que le serveur a lu dans la page d'une vidéo TikTok : le texte posé sur
/// l'image et la transcription de ce qui est dit.
nonisolated struct VideoAnalysis: Sendable {
    /// Les lignes de texte écrites sur l'image, sans doublon.
    let screenText: String?
    /// La transcription de ce qui est dit.
    let speech: String?

    static let none = VideoAnalysis(screenText: nil, speech: nil)

    var isEmpty: Bool { screenText == nil && speech == nil }
}

// MARK: - Les erreurs

nonisolated enum ShareFailure: Error {
    case signedOut
    case unsupportedLink
    case transport
    case server
}

// MARK: - Ce que rend le serveur

/// Un film ou une série proposé pour la vidéo.
nonisolated struct ShareCandidate: Identifiable, Hashable, Sendable {
    let tmdbId: Int
    let isSeries: Bool
    let title: String
    let posterPath: String?
    let overview: String?
    let voteAverage: Double?
    let genreIds: [Int]
    let releaseDate: String?
    let seasonCount: Int?
    /// Le titre est écrit dans la légende de la vidéo.
    let inCaption: Bool

    var id: String { isSeries ? "tv-\(tmdbId)" : "movie-\(tmdbId)" }

    var year: String? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return String(releaseDate.prefix(4))
    }

    /// L'affiche du cadre, assez grande pour un écran Retina.
    var largePosterURL: URL? {
        guard let posterPath else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w500\(posterPath)")
    }

    var posterURL: URL? {
        guard let posterPath else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w185\(posterPath)")
    }

    /// Ce que le serveur attend pour ranger le film : les mêmes champs que
    /// `setMediaStatus`.
    var payload: [String: Any] {
        var item: [String: Any] = [
            "id": id,
            "tmdbId": tmdbId,
            "mediaType": isSeries ? "tv" : "movie",
            "title": title,
            "genreIds": genreIds,
        ]
        if let posterPath { item["posterPath"] = posterPath }
        if let overview, !overview.isEmpty { item["overview"] = overview }
        if let voteAverage { item["voteAverage"] = voteAverage }
        if let releaseDate, !releaseDate.isEmpty { item["releaseDate"] = releaseDate }
        return item
    }
}

/// Ce que le serveur a lu dans la vidéo.
nonisolated struct ShareResolution: Sendable {
    let platform: String?
    let sourceURL: String?
    let author: String?
    let caption: String?
    /// Ce que le serveur a lu dans la page de la vidéo (TikTok) : texte posé
    /// sur l'image et transcription.
    let analysis: VideoAnalysis
    let candidates: [ShareCandidate]

    static let empty = ShareResolution(platform: nil, sourceURL: nil, author: nil, caption: nil, analysis: .none, candidates: [])

    /// Les noms propres ne se traduisent pas.
    var platformName: String? {
        platform == "tiktok" ? "TikTok" : nil
    }
}

/// Où le film a fini.
nonisolated enum ShareOutcome: Equatable, Sendable {
    case added(title: String, season: Int?)
    case alreadyQueued(title: String)
    case alreadySeen(title: String)
}

// MARK: - Le client

nonisolated struct ShareClient: Sendable {
    func resolve(url: URL, text: String?) async throws -> ShareResolution {
        var body: [String: Any] = ["url": url.absoluteString]
        if let text { body["text"] = String(text.prefix(2000)) }
        let data = try await post("resolvesharedlink", body: body)
        let dto = try JSONDecoder().decode(ResolveDTO.self, from: data)
        return ShareResolution(
            platform: dto.platform,
            sourceURL: dto.sourceURL,
            author: dto.author,
            caption: dto.caption,
            analysis: VideoAnalysis(screenText: dto.screenText, speech: dto.speech),
            candidates: dto.results.compactMap(\.candidate)
        )
    }

    func search(_ query: String) async throws -> [ShareCandidate] {
        let data = try await post("searchtitles", body: ["query": query])
        return try JSONDecoder().decode(ResolveDTO.self, from: data).results.compactMap(\.candidate)
    }

    func add(_ candidate: ShareCandidate, sourceURL: String?, author: String?) async throws -> ShareOutcome {
        var body: [String: Any] = ["item": candidate.payload]
        if let sourceURL {
            var source: [String: Any] = ["url": sourceURL]
            if let author { source["author"] = author }
            body["source"] = source
        }
        let data = try await post("addsharedtowatchlist", body: body)
        let dto = try JSONDecoder().decode(AddDTO.self, from: data)
        switch dto.status {
        case "alreadyQueued": return .alreadyQueued(title: candidate.title)
        case "alreadySeen": return .alreadySeen(title: candidate.title)
        default: return .added(title: candidate.title, season: dto.season)
        }
    }

    // MARK: Transport

    private func post(_ function: String, body: [String: Any]) async throws -> Data {
        guard let url = Self.endpoint(function) else { throw ShareFailure.server }
        let token = try await ShareSession.idToken()

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(ShareLanguage.tmdbTag, forHTTPHeaderField: "Accept-Language")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        // Pas de jeton App Check : l'extension n'est pas enregistrée auprès
        // d'App Attest. Le serveur tourne en mode `monitor`, qui laisse
        // passer. Passer en `enforce` demandera d'enregistrer l'extension
        // comme application dans la console Firebase.
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if error is CancellationError { throw error }
            if let urlError = error as? URLError, urlError.code == .cancelled { throw CancellationError() }
            throw ShareFailure.transport
        }
        guard let http = response as? HTTPURLResponse else { throw ShareFailure.server }
        switch http.statusCode {
        case 200...299: return data
        case 400 where function == "resolvesharedlink": throw ShareFailure.unsupportedLink
        case 401: throw ShareFailure.signedOut
        default: throw ShareFailure.server
        }
    }

    /// Même construction que `APIEndpoints.buildURL` dans l'app : l'hôte de
    /// référence est celui d'une fonction, on le remplace par celui du service
    /// commun, `api`, où la fonction se lit dans le chemin. Coller un lien,
    /// chercher et ajouter ne réveillent ainsi qu'un serveur.
    private static func endpoint(_ function: String) -> URL? {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "BACKEND_BASE_HOST") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, raw != "$(BACKEND_BASE_HOST)", let dash = raw.firstIndex(of: "-") else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api" + raw[dash...]
        components.path = "/" + function
        return components.url
    }
}

// MARK: - DTO

private nonisolated struct ResolveDTO: Decodable {
    let platform: String?
    let sourceURL: String?
    let author: String?
    let caption: String?
    let screenText: String?
    let speech: String?
    let results: [Row]

    enum CodingKeys: String, CodingKey {
        case platform, author, caption, results, speech
        case sourceURL = "source_url"
        case screenText = "screen_text"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        platform = try container.decodeIfPresent(String.self, forKey: .platform)
        sourceURL = try container.decodeIfPresent(String.self, forKey: .sourceURL)
        author = try container.decodeIfPresent(String.self, forKey: .author)
        caption = try container.decodeIfPresent(String.self, forKey: .caption)
        screenText = try container.decodeIfPresent(String.self, forKey: .screenText)
        speech = try container.decodeIfPresent(String.self, forKey: .speech)
        results = try container.decodeIfPresent([Row].self, forKey: .results) ?? []
    }

    nonisolated struct Row: Decodable {
        let id: Int
        let title: String?
        let overview: String?
        let posterPath: String?
        let voteAverage: Double?
        let genreIds: [Int]?
        let releaseDate: String?
        let mediaType: String?
        let seasonCount: Int?
        let inCaption: Bool?

        enum CodingKeys: String, CodingKey {
            case id, title, overview
            case posterPath = "poster_path"
            case voteAverage = "vote_average"
            case genreIds = "genre_ids"
            case releaseDate = "release_date"
            case mediaType = "media_type"
            case seasonCount = "season_count"
            case inCaption = "in_caption"
        }

        var candidate: ShareCandidate? {
            guard let title, !title.isEmpty else { return nil }
            return ShareCandidate(
                tmdbId: id,
                isSeries: mediaType == "tv",
                title: title,
                posterPath: posterPath,
                overview: overview,
                voteAverage: voteAverage,
                genreIds: genreIds ?? [],
                releaseDate: releaseDate,
                seasonCount: seasonCount,
                inCaption: inCaption ?? false
            )
        }
    }
}

private nonisolated struct AddDTO: Decodable {
    let status: String
    let season: Int?
}
