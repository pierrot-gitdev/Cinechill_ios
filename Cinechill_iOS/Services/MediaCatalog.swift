//
//  MediaCatalog.swift
//  Cinechill_iOS
//

import Foundation

/// Répertoire partagé des genres et des plateformes.
///
/// La galerie a besoin des noms de genres, la watchlist des logos de
/// plateformes, et l'accueil chargeait déjà les deux de son côté. Un seul
/// point d'entrée évite d'appeler `getmoviegenres` et `getmovieproviders`
/// une fois par écran — les réponses sont de toute façon mises en cache sur
/// disque par `BackendPopularClient`.
@Observable
@MainActor
final class MediaCatalog {
    private(set) var genreNames: [Int: String] = [:]
    private(set) var platforms: [StreamingPlatform] = []

    private let client: any HomeMetadataFetching
    /// La langue sous laquelle le répertoire courant a été chargé. Les noms
    /// de genres et de plateformes viennent de TMDB traduits : ils sont à
    /// refaire dès que la langue change, pas seulement au premier écran.
    private var loadedLanguage: AppLanguage?
    /// Le pays des plateformes chargées. Chaque pays a les siennes.
    private(set) var loadedRegion: String?

    /// Le client par défaut est construit dans le corps de l'initialiseur, et
    /// non en valeur par défaut de paramètre : ces expressions sont
    /// type-vérifiées hors de l'isolation de la classe, ce qui interdit d'y
    /// appeler un initialiseur isolé au main actor.
    init() {
        self.client = BackendPopularClient()
    }

    init(client: any HomeMetadataFetching) {
        self.client = client
    }

    func loadIfNeeded() async {
        let language = AppLanguage.current
        // Un premier chargement raté se retente : la langue n'est notée comme
        // chargée qu'une fois les genres et les plateformes arrivés. Les
        // plateformes seules ne suffisaient pas : des genres ratés ne se
        // retentaient jamais.
        let region = WatchRegion.current
        guard loadedLanguage != language || loadedRegion != region
            || platforms.isEmpty || genreNames.isEmpty else { return }
        if loadedRegion != region {
            // Les plateformes de l'ancien pays ne restent pas à cocher
            // pendant que les nouvelles arrivent.
            platforms = []
            loadedRegion = region
        }
        loadedLanguage = language

        if let genres = try? await client.movieGenres() {
            genreNames = Dictionary(
                genres.map { ($0.id, $0.name) },
                uniquingKeysWith: { first, _ in first }
            )
        }
        if let providers = try? await client.movieProviders() {
            // Un autre pays a pu être choisi pendant la lecture.
            guard WatchRegion.current == region else { return await loadIfNeeded() }
            platforms = StreamingPlatform.curated(from: providers, region: region)
        }
        if platforms.isEmpty || genreNames.isEmpty { loadedLanguage = nil }
    }

    func name(forGenre id: Int) -> String? {
        genreNames[id]
    }

    func platform(forProvider id: Int) -> StreamingPlatform? {
        platforms.first { $0.providerID == id }
    }
}
