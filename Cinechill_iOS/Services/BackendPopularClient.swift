import Foundation

enum BackendPopularClientError: LocalizedError {
    case missingBaseURL
    case invalidURL
    case unsupportedMediaType
    case transport(message: String)
    case httpStatus(code: Int, message: String?)
    case decoding(message: String)

    var errorDescription: String? {
        switch self {
        case .missingBaseURL:
            return String(localized: "URL backend absente. Définis BACKEND_BASE_HOST dans Project.xcconfig.", bundle: .app)
        case .invalidURL:
            return String(localized: "URL backend invalide.", bundle: .app)
        case .unsupportedMediaType:
            return String(localized: "Le backend popular supporte uniquement les films.", bundle: .app)
        case .transport(let message):
            return String(localized: "Erreur réseau backend popular : \(message)", bundle: .app)
        case .httpStatus(let code, let message):
            if let message, !message.isEmpty {
                return String(localized: "Backend popular (HTTP \(code)) : \(message)", bundle: .app)
            }
            return String(localized: "Erreur backend popular (HTTP \(code)).", bundle: .app)
        case .decoding(let message):
            return String(localized: "Impossible de lire la réponse backend. \(message)", bundle: .app)
        }
    }
}

protocol HomeMetadataFetching: Sendable {
    func movieGenres() async throws -> [TMDBGenre]
    func movieProviders() async throws -> [TMDBWatchProvider]
    /// L'affiche qui illustre chaque genre, par identifiant de genre.
    func genreCovers() async throws -> [Int: String]
}

/// Les lectures en route, partagées par toutes les instances du client.
///
/// L'accueil et `MediaCatalog` demandent les genres et les plateformes au même
/// instant, chacun avec son client : le cache du disque n'avait pas encore la
/// réponse, et la requête partait deux fois à chaque ouverture.
private actor InFlightReads {
    static let shared = InFlightReads()

    private var tasks: [String: Task<Data, any Error>] = [:]

    func data(for key: String, load: @escaping @Sendable () async throws -> Data) async throws -> Data {
        if let running = tasks[key] { return try await running.value }
        // Une tâche à part : un écran qui se ferme n'annule pas la lecture
        // qu'un autre attend.
        let task = Task { try await load() }
        tasks[key] = task
        defer { tasks[key] = nil }
        return try await task.value
    }
}

struct BackendPopularClient: PopularPageFetching, HomeMetadataFetching, Sendable {
    private let cache: DiskCache

    /// Les genres, les plateformes et les couvertures bougent quelques fois par
    /// an : les redemander toutes les six heures n'apprenait rien.
    private static let referenceTTL: TimeInterval = 7 * 24 * 3600

    // Le suffixe de version isole ce cache de celui d'avant le correctif du
    // filtre plateformes (location/achat exclus) : sans lui, les réponses déjà
    // sur disque continueraient de servir l'ancien résultat jusqu'à leur
    // expiration naturelle, jusqu'à 6 h après le déploiement du correctif.
    init(cache: DiskCache = DiskCache(name: "api_v2")) {
        self.cache = cache
    }

    func popularPage(
        mediaType: MediaType,
        page: Int,
        genreID: Int?,
        providerIDs: [Int],
        fresh: Bool
    ) async throws -> TMDBPagedResults {
        guard mediaType == .movie else {
            throw BackendPopularClientError.unsupportedMediaType
        }
        guard BackendConfiguration.baseURL != nil else {
            throw BackendPopularClientError.missingBaseURL
        }
        guard let url = APIEndpoints.popularMovies(page: page, genreID: genreID, providerIDs: providerIDs) else {
            throw BackendPopularClientError.invalidURL
        }
        return try await fetch(TMDBPagedResults.self, from: url, fresh: fresh)
    }

    func movieGenres() async throws -> [TMDBGenre] {
        guard let url = APIEndpoints.movieGenres() else {
            throw BackendPopularClientError.invalidURL
        }
        let response = try await fetch(TMDBGenresResponse.self, from: url, ttl: Self.referenceTTL)
        return response.genres.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
    }

    func movieProviders() async throws -> [TMDBWatchProvider] {
        guard let url = APIEndpoints.movieProviders() else {
            throw BackendPopularClientError.invalidURL
        }
        let response = try await fetch(TMDBWatchProvidersResponse.self, from: url, ttl: Self.referenceTTL)
        return response.results.sorted { lhs, rhs in
            let leftPriority = lhs.displayPriority ?? Int.max
            let rightPriority = rhs.displayPriority ?? Int.max
            if leftPriority != rightPriority {
                return leftPriority < rightPriority
            }
            return lhs.providerName.localizedCaseInsensitiveCompare(rhs.providerName) == .orderedAscending
        }
    }

    func genreCovers() async throws -> [Int: String] {
        guard let url = APIEndpoints.genreCovers() else {
            throw BackendPopularClientError.invalidURL
        }
        let response = try await fetch(GenreCoversResponse.self, from: url, ttl: Self.referenceTTL)
        return Dictionary(
            response.covers.compactMap { key, path in Int(key).map { ($0, path) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func fetch<T: Decodable & Sendable>(
        _ type: T.Type, from url: URL, ttl: TimeInterval? = nil, fresh: Bool = false
    ) async throws -> T {
        // La langue et le pays voyagent dans des en-têtes, pas dans l'URL :
        // sans eux dans la clé, le cache resservirait les genres français à
        // qui vient de passer l'app en anglais.
        let key = "\(AppLanguage.current.tmdbTag)|\(WatchRegion.current)|\(url.absoluteString)"

        // Une réponse gardée sert tout de suite, même passé sa durée : la
        // périmée est relue en arrière-plan pour la fois suivante. L'écran ne
        // change pas sous les yeux, et l'accueil n'attend plus le réseau à la
        // première ouverture de la journée.
        if !fresh, let cached = await cache.read(for: key),
           let decoded = try? await OffMainDecoding.decode(T.self, from: cached.data) {
            if cached.isExpired { refreshInBackground(url, key: key, ttl: ttl) }
            return decoded
        }

        do {
            let data = try await InFlightReads.shared.data(for: key) {
                let data = try await networkFetch(from: url)
                await cache.store(data, for: key, ttl: ttl)
                return data
            }
            return try await decode(T.self, from: data, url: url)
        } catch {
            if let stale = await cache.read(for: key),
               let decoded = try? await OffMainDecoding.decode(T.self, from: stale.data) {
                return decoded
            }
            throw error
        }
    }

    /// Relit une réponse périmée sans que personne ne l'attende. Elle passe par
    /// les lectures en route : un écran qui la demande au même moment se joint
    /// à elle au lieu d'en lancer une seconde. Un échec garde l'ancienne.
    private func refreshInBackground(_ url: URL, key: String, ttl: TimeInterval?) {
        let cache = cache
        Task(priority: .utility) {
            _ = try? await InFlightReads.shared.data(for: key) {
                let data = try await networkFetch(from: url)
                await cache.store(data, for: key, ttl: ttl)
                return data
            }
        }
    }

    private func networkFetch(from url: URL) async throws -> Data {
        var request = await URLRequest(backend: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                throw CancellationError()
            }
            if error is CancellationError { throw error }
            throw BackendPopularClientError.transport(message: error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw BackendPopularClientError.httpStatus(code: -1, message: nil)
        }
        guard (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8)
            throw BackendPopularClientError.httpStatus(code: http.statusCode, message: msg)
        }
        return data
    }

    private func decode<T: Decodable & Sendable>(_ type: T.Type, from data: Data, url: URL) async throws -> T {
        do {
            return try await OffMainDecoding.decode(T.self, from: data)
        } catch {
            let body = String(data: data, encoding: .utf8) ?? "<body non lisible>"
            throw BackendPopularClientError.decoding(message: "URL: \(url.absoluteString) · Réponse: \(body)")
        }
    }
}
