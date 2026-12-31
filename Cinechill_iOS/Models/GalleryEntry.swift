import Foundation

struct GalleryEntry: Identifiable, Hashable, Codable, Sendable {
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
    /// Le coup de cœur, s'il a été posé. L'absence ne dit pas « pas aimé » :
    /// elle dit « rien déclaré », et ne pénalise jamais le film.
    let lovedAt: Date?
    /// « Pas aimé », répondu le lendemain d'un film. Le film compte comme vu
    /// (il n'est plus proposé), mais le serveur ne le lit jamais comme un goût.
    let dislikedAt: Date?
    /// La saison, si l'entrée en est une. Une série ne se range que saison par
    /// saison : `nil` veut toujours dire « un film ».
    let seasonFacts: SeasonFacts?
    /// La durée d'un film, en minutes, écrite par le serveur. `0` : TMDB ne la
    /// connaît pas. `nil` : pas encore demandée. Sur une saison, seule sa
    /// présence compte, les épisodes disent la durée.
    let runtime: Int?
    /// Le réalisateur et la saga d'un film, quand le serveur les a écrits. Ils
    /// rangent la galerie, et disent si un badge a pu tomber (`BadgeTally`).
    let director: String?
    let collectionId: Int?
    let collectionTotal: Int?
    /// Combien de fois le film a été vu, une fois au moins. Le serveur n'écrit
    /// le champ qu'à partir de deux.
    let viewCount: Int

    /// Ce que le serveur accepte.
    static let viewCounts = 1 ... 99

    /// Vu plusieurs fois : l'affiche porte alors le badge.
    var isRewatched: Bool { viewCount > 1 }

    var isLoved: Bool { lovedAt != nil }

    var isDisliked: Bool { dislikedAt != nil }

    var opinion: LibraryStore.Opinion {
        if isLoved { return .loved }
        return isDisliked ? .disliked : .none
    }

    var isSeason: Bool { seasonFacts != nil }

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
        lovedAt: Date? = nil,
        dislikedAt: Date? = nil,
        seasonFacts: SeasonFacts? = nil,
        runtime: Int? = nil,
        director: String? = nil,
        collectionId: Int? = nil,
        collectionTotal: Int? = nil,
        viewCount: Int = 1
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
        self.lovedAt = lovedAt
        self.dislikedAt = dislikedAt
        self.seasonFacts = seasonFacts
        self.runtime = runtime
        self.director = director
        self.collectionId = collectionId
        self.collectionTotal = collectionTotal
        self.viewCount = viewCount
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
        self.lovedAt = nil
        self.dislikedAt = nil
        self.seasonFacts = item.season.map { SeasonFacts(season: $0) }
        self.runtime = nil
        self.director = nil
        self.collectionId = nil
        self.collectionTotal = nil
        self.viewCount = 1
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
}

