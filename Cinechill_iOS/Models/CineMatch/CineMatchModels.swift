//
//  CineMatchModels.swift
//  Cinechill_iOS
//

import Foundation

// Les modèles de CinéMatch. Tout est `nonisolated` : ils traversent le client
// réseau, qui ne tourne pas sur le main actor. Le projet isole par défaut
// tout type sur le main actor (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`) ;
// sans `nonisolated`, ces données pures ne pourraient plus être `Sendable`.

/// Avec qui on regarde. `family`, « Des enfants regardent », fait écarter au
/// serveur l'horreur et les films interdits aux moins de 16 ans. `duo` ne se
/// choisit plus ; il reste pour relire une soirée gardée avant.
nonisolated enum CineMatchCompany: String, CaseIterable, Codable, Sendable {
    case alone, duo, family
}

/// La durée voulue. short < 90 min, medium 90 à 120, long > 120, any sans
/// filtre ; le serveur peut l'élargir par paliers s'il manque de films.
nonisolated enum CineMatchDuration: String, CaseIterable, Codable, Sendable {
    case short, medium, long, any
}

/// Le scénario de la soirée : ce qui vaut pour toute la recherche, réglé
/// depuis « Ce soir ».
nonisolated struct CineMatchSituation: Equatable, Codable, Sendable {
    var company: CineMatchCompany = .alone
    var duration: CineMatchDuration = .any
    /// Les ids provider TMDB en chaîne (« 8 », « 119 »…). Vide : pas de filtre.
    var platformIDs: [String] = []
    /// Films seulement : ceux qui se louent comptent aussi. Sans plateforme
    /// cochée, on ne cherche que ceux-là. Le serveur l'ignore pour une série.
    var includesRentals: Bool = false
    /// Séries seulement. Le serveur l'ignore pour un film.
    var engagement: CineMatchEngagement = .any
}

/// Le temps total qu'on accepte de donner à une série. Une série ne se
/// choisit pas pour une soirée, on choisit dans quoi s'engager. Le serveur en
/// fait un filtre souple, jamais un mur.
///
/// C'était la seconde question du parcours ; elle vit depuis le lot 1 dans
/// « Ce soir », à côté de la durée d'un épisode : elle décrit la soirée, pas
/// l'envie.
nonisolated enum CineMatchEngagement: String, CaseIterable, Codable, Sendable {
    case mini, season, long, any
}

/// Les dix styles de l'écran de départ, dans l'ordre du serveur
/// (`fiche.STYLES`). Un film appartient à chaque style dont il porte un
/// genre : Heat est à la fois un thriller et un film d'action.
///
/// Le style ne retire aucun candidat des cinq : il choisit seulement les six
/// films qu'on propose comme point de départ.
nonisolated enum CineMatchStyle: String, CaseIterable, Hashable, Codable, Sendable {
    case thriller, action, scifi, comedy, drama, romance, horror, animation, history, documentary
}

/// « Comme Heat, mais… ? » : ce qu'on change au film choisi. Le serveur ne
/// propose que celles qui ont un sens pour lui : rien de plus récent qu'un
/// film de 2023, rien de moins connu qu'un film confidentiel.
nonisolated enum CineMatchTweak: String, CaseIterable, Hashable, Codable, Sendable {
    case recent, lesser, lighter, darker
}

/// « Tu veux retrouver quoi de Heat ? » : un aspect du film choisi, que les
/// cinq doivent partager (une situation, un lieu, une ambiance…). `key` est
/// ce que le serveur attend en retour ; `label`, le texte affiché, dans la
/// langue de l'app et le même pour tous les films (« Un duo comique »).
nonisolated struct CineMatchFacet: Identifiable, Hashable, Codable, Sendable {
    let key: String
    let label: String

    var id: String { key }
}

nonisolated extension String {
    /// Le texte d'une facette après deux-points : « Comme Shrek : un duo
    /// comique ». Le serveur les écrit toutes avec un premier mot courant,
    /// jamais un nom propre.
    var afterColon: String { prefix(1).lowercased() + dropFirst() }
}

/// L'écran qui suit le film de départ : soit ses facettes, soit les films de
/// la galerie proches de lui (« Plutôt du côté de… ? »), et les retouches qui
/// ont un sens pour lui.
nonisolated struct CineMatchNearPage: Equatable, Sendable {
    let anchorID: Int
    /// Six au plus, le plus proche d'abord. Moins de deux : l'écran est passé.
    let films: [CineMatchGalleryFilm]
    /// Cinq au plus. Deux ou plus : elles remplacent l'écran des films.
    let facets: [CineMatchFacet]
    /// Vide : l'écran « Comme Heat, mais… ? » est passé.
    let tweaks: [CineMatchTweak]

    init(anchorID: Int, films: [CineMatchGalleryFilm], facets: [CineMatchFacet] = [],
         tweaks: [CineMatchTweak]) {
        self.anchorID = anchorID
        self.films = films
        self.facets = facets
        self.tweaks = tweaks
    }

    /// Assez de facettes pour que choisir veuille dire quelque chose.
    var asksFacets: Bool { facets.count >= 2 }
}

/// Une tuile de l'écran de départ : un style, le nombre de films de la
/// galerie qui en sont, et trois de leurs affiches.
nonisolated struct CineMatchStyleTile: Identifiable, Hashable, Sendable {
    let style: CineMatchStyle
    let count: Int
    let films: [CineMatchGalleryFilm]

    var id: CineMatchStyle { style }
}

/// Six films d'un style, proposés comme point de départ.
nonisolated struct CineMatchStarterPage: Equatable, Sendable {
    let style: CineMatchStyle
    /// La page rendue : le serveur revient à la première une fois le style
    /// parcouru.
    let page: Int
    let films: [CineMatchGalleryFilm]
    /// Faux quand le style tient sur une page : « Pas ceux-là » ramènerait
    /// les mêmes.
    let hasMore: Bool
    /// Tous les films du style ont été montrés : le serveur repart du
    /// début, et la liste des films montrés repart de cette page.
    var restarted: Bool = false
}

/// Où en est l'histoire d'une série proposée. La carte l'écrit toujours :
/// commencer une série annulée, c'est savoir qu'elle n'aura pas de fin.
nonisolated enum CineMatchSeriesStatus: String, Codable, Sendable {
    case ended, returning, canceled
}

/// Un film de la galerie, montré en affiche : sur les tuiles et parmi les films
/// de départ.
nonisolated struct CineMatchGalleryFilm: Identifiable, Hashable, Codable, Sendable {
    let id: Int
    let title: String
    let posterPath: String?
    let releaseDate: String?
    let genreIDs: [Int]

    /// La grille des films de départ. Sur trois colonnes, l'affiche fait 108 à
    /// 120 points : `w342` suffit, `w500` pesait deux fois plus. Sur deux
    /// colonnes, au texte agrandi, elle passe 180 points : `w342` y serait floue.
    func posterURL(isWide: Bool) -> URL? { url(size: isWide ? "w500" : "w342") }

    /// Les trois petites affiches d'une tuile de styles, une cinquantaine de
    /// points chacune.
    var thumbURL: URL? { url(size: "w185") }

    private func url(size: String) -> URL? {
        guard let posterPath, !posterPath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(posterPath)")
    }
}

/// « Lequel est le plus sombre ? » : deux films de la galerie. Les réponses
/// apprennent au moteur ce que « Plus sombre » veut dire ; la question ne
/// revient pas plus d'une fois par jour et s'arrête quand c'est appris.
nonisolated struct CineMatchDarkerQuestion: Hashable, Sendable {
    let first: CineMatchGalleryFilm
    let second: CineMatchGalleryFilm
}

/// Un des cinq films proposés, ou la proposition du jour. Une série y entre
/// aussi : `item` en est alors le dossier, et la durée celle d'un épisode.
/// Pourquoi un des cinq est là, dit sous son titre. Le serveur ne la donne
/// que s'il en a une solide.
nonisolated enum CineMatchReason: Hashable, Codable, Sendable {
    /// Le film porte ce qu'on a voulu retrouver du film de départ (« Un
    /// braquage »).
    case facet(String)
    /// Il partage avec le film de départ quelque chose de rare.
    case shared(String)
    /// Il ressemble surtout à ce coup de cœur.
    case loved(title: String)
}

/// Pourquoi on écarte un des cinq, en un toucher (lot 1, 16 novembre 2026).
/// Les quatre premières ne valent que pour la soirée ; « Ne plus me le proposer »
/// l'écarte pour toujours.
nonisolated enum CineMatchRefusalReason: String, Codable, Sendable {
    /// « Pas ce genre » : son genre est écarté ce soir.
    case genre
    /// « Trop sombre » : la soirée cherche plus léger.
    case lighter
    /// « Trop léger » : la soirée cherche plus de tension.
    case darker
    /// « Trop long » : la soirée cherche plus court.
    case shorter
    /// « Ne plus me le proposer » : plus jamais proposé.
    case taste
}

/// Ce qu'on a pensé d'un des cinq qu'on avait déjà vu. Les mêmes réponses que
/// la question du lendemain.
nonisolated enum CineMatchOpinion: String, Codable, Sendable {
    case loved, liked, disliked
}

/// Le ton d'un des cinq, d'après sa fiche : il décide si l'on propose « Trop
/// sombre » ou « Trop léger » quand on l'écarte.
nonisolated enum CineMatchTone: String, Codable, Sendable {
    case dark, light
}

/// Ce qui borne une soirée sans film : son début, son abandon (et l'écran où
/// il a eu lieu), ou « Aucun de ces films ne me tente ».
nonisolated enum CineMatchEveningEvent: String, Sendable {
    case start, abandon, nothing
}

nonisolated struct CineMatchFilm: Identifiable, Hashable, Codable, Sendable {
    let item: MediaItem
    /// La durée du film, ou celle d'un épisode.
    let runtimeMinutes: Int?
    let providerIDs: [Int]
    /// Où le louer ce soir, dans l'ordre du serveur.
    var rentalShops: [StreamingPlatform] = []
    let trailerKey: String?
    /// Séries seulement : épisodes des saisons sorties.
    var episodeCount: Int? = nil
    /// Séries seulement.
    var status: CineMatchSeriesStatus? = nil
    /// La ligne de raison, s'il y en a une.
    var reason: CineMatchReason? = nil
    /// Son ton, s'il est connu.
    var tone: CineMatchTone? = nil

    var id: Int { item.tmdbId }

    var isSeries: Bool { item.mediaType == .tv }

    /// La saison par laquelle on commence une série proposée : la première,
    /// toujours. CinéMatch ne propose jamais de reprendre en route.
    var firstSeason: MediaItem {
        MediaItem(
            tmdbId: item.tmdbId,
            mediaType: .tv,
            title: item.title,
            posterPath: item.posterPath,
            overview: item.overview,
            voteAverage: item.voteAverage,
            voteCount: item.voteCount,
            genreIds: item.genreIds,
            releaseDate: item.releaseDate,
            season: 1,
            seasonCount: item.seasonCount
        )
    }

    var trailerURL: URL? {
        guard let trailerKey, !trailerKey.isEmpty else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(trailerKey)")
    }

    var trailerAppURL: URL? {
        guard let trailerKey, !trailerKey.isEmpty else { return nil }
        return URL(string: "youtube://www.youtube.com/watch?v=\(trailerKey)")
    }

    /// Où ouvrir le film, une plateforme à la fois : celle qu'on affiche
    /// d'abord, par son app puis par son site. Toutes les apps passaient avant
    /// les sites : « Lancer sur Netflix » ouvrait Prime Video quand l'app
    /// Netflix n'était pas installée.
    func watchLinks(preferring platformIDs: [String]) -> [CineMatchWatchLink] {
        orderedProviderIDs(preferring: platformIDs)
            .map {
                CineMatchWatchLink(
                    appURLs: StreamingProviderLink.appURLs(forProviderID: $0, title: item.title),
                    webURL: TMDBDetailWatchProviderItem.webURL(forProviderID: $0)
                )
            }
            .filter { !$0.appURLs.isEmpty || $0.webURL != nil }
    }

    /// La plateforme à afficher : une des siennes si le film y est, sinon la
    /// première où il est.
    func providerID(preferring platformIDs: [String]) -> Int? {
        orderedProviderIDs(preferring: platformIDs).first
    }

    /// Où louer ce film, s'il n'est sur aucune des plateformes données. Une
    /// boutique qu'on sait ouvrir passe devant les autres.
    func rentalShop(unlessOn platformIDs: [String]) -> StreamingPlatform? {
        let included = Set(platformIDs.compactMap { Int($0) })
        guard !providerIDs.contains(where: included.contains) else { return nil }
        return rentalShops.first { StreamingProviderLink.rentalURL(forProviderID: $0.providerID, title: item.title) != nil }
            ?? rentalShops.first
    }

    /// Ordre stable : celles de la personne d'abord, chacune gardant sa place
    /// relative dans la réponse du serveur.
    private func orderedProviderIDs(preferring platformIDs: [String]) -> [Int] {
        let preferred = Set(platformIDs.compactMap { Int($0) })
        let mine = providerIDs.filter { preferred.contains($0) }
        let others = providerIDs.filter { !preferred.contains($0) }
        return mine + others
    }
}

/// Les adresses d'un film sur une plateforme : son app, puis son site.
nonisolated struct CineMatchWatchLink: Equatable, Sendable {
    let appURLs: [URL]
    let webURL: URL?
}

/// Ce que le serveur a dû relâcher pour trouver assez de films, pour que
/// l'app le dise.
nonisolated struct CineMatchWidening: Equatable, Codable, Sendable {
    let duration: Bool
    let platforms: Bool
}

/// Ce que la soirée permet est loin du titre choisi.
nonisolated struct CineMatchDistance: Equatable, Codable, Sendable {
    /// Aucun des cinq ne lui ressemble vraiment. Faux : certains conviennent,
    /// mais d'autres plateformes en ont de bien plus proches.
    let isFar: Bool
    /// De plus proches existent hors des plateformes demandées.
    let elsewhere: Bool
}

nonisolated struct CineMatchFiveResponse: Equatable, Sendable {
    let films: [CineMatchFilm]
    /// `nil` : rien n'a été élargi.
    let widening: CineMatchWidening?
    /// `nil` : les films sont proches, ou le serveur ne sait pas le dire.
    var distance: CineMatchDistance? = nil
    /// La séance écrite côté serveur : un remplacement s'y raccroche.
    var sessionID: String? = nil
    /// Remplacement seulement : les films gardés que le serveur remplace aussi,
    /// parce qu'un refus motivé les écarte (« Trop long » et plus long encore).
    var dropped: [Int] = []
}

/// Remplacer les films déjà vus ou écartés d'une proposition, en un seul
/// calcul.
///
/// On peut en marquer plusieurs des cinq : chacun se marque d'abord, sans
/// rien recalculer, et le calcul part une fois, pour tous. Les films gardés
/// restent à leur place ; le serveur ne renvoie que les remplaçants, un par
/// film marqué.
nonisolated struct CineMatchReplacement: Equatable, Sendable {
    let sessionID: String?
    /// Les films restés dans la proposition : ils ne doivent pas revenir.
    let keepIDs: [Int]
    /// Les films déjà vus, à remplacer.
    let seenIDs: [Int]
    /// Les films écartés (« Pas celui-là »), à remplacer.
    var refusedIDs: [Int] = []
    /// Pourquoi, pour ceux dont on l'a dit. La demande porte ses raisons : leur
    /// envoi séparé (`recordPass`) peut arriver après elle.
    var reasons: [Int: CineMatchRefusalReason] = [:]
}

nonisolated enum CineMatchExposureKind: String, Sendable {
    case five, daily, poster
}

/// Ce que la personne ouvre sur un titre proposé, avant de le lancer ou de
/// l'écarter. Bien plus fréquent qu'un lancement : c'est ce qui dit, soirée
/// après soirée, si les propositions intéressent.
nonisolated enum CineMatchInterest: String, Sendable {
    case synopsis
    case trailer
}
