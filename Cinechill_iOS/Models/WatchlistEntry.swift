import Foundation

/// Qui a recommandé un film, conservé sur l'entrée de watchlist.
///
/// L'identifiant d'un document de watchlist est celui du film, pas d'un
/// événement : deux amis qui recommandent le même titre alimentent donc ce
/// tableau plutôt que de créer deux entrées. Un film recommandé trois fois
/// est un signal, pas un doublon.
struct Recommender: Hashable, Codable, Sendable {
    let uid: String
    let displayName: String
    let avatarURL: URL?
    let at: Date

    var initial: String {
        guard let first = displayName.first else { return "?" }
        return String(first).uppercased()
    }
}

/// La vidéo TikTok d'où vient un film mis de côté, par le bouton Partager
/// ou par un lien collé. Écrite par `addSharedToWatchlist`, jamais par l'app
/// elle-même. Une autre plateforme lue sur le serveur est ignorée au
/// décodage (`LibraryStore.socialSources(from:)`).
struct SocialSource: Hashable, Codable, Sendable {
    enum Platform: String, Codable, Sendable {
        case tiktok

        /// Les noms propres ne se traduisent pas.
        var name: String {
            switch self {
            case .tiktok: "TikTok"
            }
        }
    }

    let platform: Platform
    let url: URL
    let author: String?
    let at: Date
}

struct WatchlistEntry: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let tmdbId: Int
    let mediaType: MediaType
    let title: String
    let posterPath: String?
    let overview: String?
    let voteAverage: Double?
    let genreIds: [Int]
    let releaseDate: String?
    let addedAt: Date
    /// Vide pour tout film ajouté par soi-même — c'est ce qui distingue la
    /// section « Recommandés par vos amis » du reste de la liste.
    let recommendedBy: [Recommender]
    /// La saison, si l'entrée en est une.
    let seasonFacts: SeasonFacts?
    /// L'épisode à lancer, pour une saison.
    ///
    /// **Ce n'est pas un état.** La saison est « à voir » tant qu'elle n'est
    /// pas vue, et elle ne connaît aucun intermédiaire. Ce champ dit seulement
    /// quoi lancer ce soir, au même titre que la durée ou la plateforme d'une
    /// ligne de film ; il est facultatif, et une saison peut être marquée vue
    /// d'un tap sans qu'il ait jamais été renseigné.
    let nextEpisode: Int?
    /// Les vidéos qui l'ont fait mettre de côté, la plus récente d'abord.
    /// Vide pour tout ce qui n'est pas passé par le bouton Partager.
    let socialSources: [SocialSource]
    /// Le jour où le serveur retirera l'entrée. `nil` tant que le compte n'a
    /// pas de délai : rien ne s'affiche alors. Voir `WatchlistExpiry`.
    let expiresAt: Date?
    /// Un film ou une saison déjà vus, qu'on veut revoir : l'entrée est aussi
    /// dans la galerie.
    let isRewatch: Bool

    /// Une saison en cours : la retirer peut vouloir dire qu'on arrête la
    /// série, ou seulement qu'on fait du tri. Il faut demander.
    var isStartedSeason: Bool { isSeason && !isRewatch && (nextEpisode ?? 1) >= 2 }

    init(
        id: String,
        tmdbId: Int,
        mediaType: MediaType,
        title: String,
        posterPath: String?,
        overview: String?,
        voteAverage: Double?,
        genreIds: [Int],
        releaseDate: String?,
        addedAt: Date,
        recommendedBy: [Recommender] = [],
        seasonFacts: SeasonFacts? = nil,
        nextEpisode: Int? = nil,
        socialSources: [SocialSource] = [],
        expiresAt: Date? = nil,
        isRewatch: Bool = false
    ) {
        self.id = id
        self.tmdbId = tmdbId
        self.mediaType = mediaType
        self.title = title
        self.posterPath = posterPath
        self.overview = overview
        self.voteAverage = voteAverage
        self.genreIds = genreIds
        self.releaseDate = releaseDate
        self.addedAt = addedAt
        self.recommendedBy = recommendedBy
        self.seasonFacts = seasonFacts
        self.nextEpisode = nextEpisode
        self.socialSources = socialSources
        self.expiresAt = expiresAt
        self.isRewatch = isRewatch
    }

    init(item: MediaItem, addedAt: Date = .now) {
        self.id = item.id
        self.tmdbId = item.tmdbId
        self.mediaType = item.mediaType
        self.title = item.title
        self.posterPath = item.posterPath
        self.overview = item.overview
        self.voteAverage = item.voteAverage
        self.genreIds = item.genreIds
        self.releaseDate = item.releaseDate
        self.addedAt = addedAt
        self.recommendedBy = []
        self.seasonFacts = item.season.map { SeasonFacts(season: $0) }
        self.nextEpisode = nil
        self.socialSources = []
        self.expiresAt = nil
        self.isRewatch = false
    }

    var mediaItem: MediaItem {
        MediaItem(
            tmdbId: tmdbId,
            mediaType: mediaType,
            title: title,
            posterPath: posterPath,
            overview: overview,
            voteAverage: voteAverage,
            voteCount: nil,
            genreIds: genreIds,
            releaseDate: releaseDate,
            season: seasonFacts?.season
        )
    }

    var isSeason: Bool { seasonFacts != nil }

    /// L'épisode à lancer, en partant du premier quand rien n'a été dit.
    var episodeToPlay: Int { nextEpisode ?? 1 }

    /// L'épisode à lancer n'est pas encore sorti : la saison ne peut pas se
    /// regarder ce soir, quoi que dise sa plateforme.
    var isAwaitingEpisode: Bool {
        guard let facts = seasonFacts else { return false }
        return SeasonFacts.isAwaiting(
            episode: episodeToPlay, aired: facts.airedEpisodes, nextAirDate: facts.nextAirDate
        )
    }

    /// Le dernier épisode de la saison est celui qu'on lance : le prochain
    /// « vu » range la saison en galerie.
    var isOnLastEpisode: Bool {
        guard let episodes = seasonFacts?.episodes, episodes > 0 else { return true }
        return episodeToPlay >= episodes
    }

    var isRecommended: Bool { !recommendedBy.isEmpty }

    /// « Par Léa », « Par Sofiane et 1 autre ». Le premier nom est toujours
    /// cité : un visage et un nom portent l'information mieux qu'un compte.
    var recommendedByText: String? {
        guard let first = recommendedBy.first else { return nil }
        let others = recommendedBy.count - 1
        guard others > 0 else { return String(localized: "Par \(first.displayName)", bundle: .app) }
        return others == 1
            ? String(localized: "Par \(first.displayName) et \(others) autre", bundle: .app)
            : String(localized: "Par \(first.displayName) et \(others) autres", bundle: .app)
    }

    /// Mis de côté depuis une vidéo, et pas recommandé par un ami : un ami
    /// passe avant une vidéo, comme dans le reste de la liste.
    var isFromSocial: Bool { !socialSources.isEmpty }

    /// « Vu sur TikTok · @cinefille », ou « Vu sur TikTok » sans auteur.
    var socialSourceText: String? {
        guard let source = socialSources.first else { return nil }
        let platform = source.platform.name
        guard let author = source.author, !author.isEmpty else {
            return String(localized: "Vu sur \(platform)", bundle: .app)
        }
        let handle = author.hasPrefix("@") ? author : "@\(author)"
        return String(localized: "Vu sur \(platform) · \(handle)", bundle: .app)
    }
}
