//
//  SwipeCard.swift
//  Cinechill_iOS
//

import Foundation

/// Une carte du deck de swipe.
///
/// Superset de `MediaItem` sur un point : `source`, qui dit quelle stratégie de
/// recommandation a ramené le film.
///
/// `voteCount` était le second, du temps où `MediaItem` ne le portait pas. Il y
/// vit maintenant — le mur de l'entrée de CinéMatch s'en sert pour ne retenir
/// que des films que beaucoup de gens ont vus — et reste ici parce que c'est le
/// meilleur proxy de « combien de gens ont vraiment vu ce film », donc ce qui
/// permet au backend d'apprendre le niveau de « niche » de l'utilisateur au fil
/// des swipes.
nonisolated struct SwipeCard: Identifiable, Hashable, Sendable, Codable {
    let tmdbId: Int
    let title: String
    let posterPath: String?
    let overview: String?
    let voteAverage: Double?
    let voteCount: Int?
    let genreIds: [Int]
    let releaseDate: String?
    let source: String?
    /// La saga du film, quand le serveur la connaît. C'est elle qui déclenche
    /// la feuille de saga après un « vu » : voir `SagaSheet`.
    let collectionID: Int?
    /// Le nombre d'opus de cette saga. En dessous de deux, il n'y a rien à
    /// proposer, et la feuille ne s'ouvre pas.
    let collectionCount: Int?
    /// Film ou série. Le deck demande « tu connais ? » sur une série entière ;
    /// ce qu'il range, lui, est toujours une saison.
    let mediaType: MediaType
    /// Les saisons sorties d'une série : ce que la carte écrit à la place du
    /// mot « série », et ce que la feuille propose de ranger d'un tap.
    let seasonCount: Int?
    /// La saison que range une décision. `nil` sur une carte du deck, qui
    /// range toujours la première ; renseignée par la feuille des saisons.
    let season: Int?
    /// Langue d'origine (`ja`, `ko`…) : c'est elle qui distingue un anime d'un
    /// Pixar, et le serveur la relit dans chaque décision.
    var originalLanguage: String? = nil
    /// Ce que le serveur a dit de la carte en la servant, renvoyé tel quel
    /// avec la décision pour le journal du deck.
    var serving: SwipeServing? = nil
    /// L'épisode à lancer, pour la saison qu'on regarde et qui part en « à
    /// voir ». `nil` partout ailleurs.
    var nextEpisode: Int? = nil

    /// Explicite, et non synthétisé : les deux champs de saga sont arrivés
    /// après les autres, et leur valeur par défaut évite de reprendre les cinq
    /// endroits qui fabriquent une carte sans jamais connaître de saga.
    init(
        tmdbId: Int,
        title: String,
        posterPath: String?,
        overview: String?,
        voteAverage: Double?,
        voteCount: Int?,
        genreIds: [Int],
        releaseDate: String?,
        source: String?,
        collectionID: Int? = nil,
        collectionCount: Int? = nil,
        mediaType: MediaType = .movie,
        seasonCount: Int? = nil,
        season: Int? = nil,
        originalLanguage: String? = nil,
        serving: SwipeServing? = nil
    ) {
        self.tmdbId = tmdbId
        self.title = title
        self.posterPath = posterPath
        self.overview = overview
        self.voteAverage = voteAverage
        self.voteCount = voteCount
        self.genreIds = genreIds
        self.releaseDate = releaseDate
        self.source = source
        self.collectionID = collectionID
        self.collectionCount = collectionCount
        self.mediaType = mediaType
        self.seasonCount = seasonCount
        self.season = season
        self.originalLanguage = originalLanguage
        self.serving = serving
    }

    /// Les familles de films auxquelles le serveur rattache la carte.
    var families: [String] { serving?.families ?? [] }

    /// La probabilité, estimée par le serveur, que la personne ait vu le film.
    var pSeen: Double? { serving?.pSeen }

    /// L'identité de la carte dans le deck : `movie-603`, `tv-1399`. Le format
    /// en fait partie, parce que les identifiants TMDB des films et des séries
    /// se recoupent — la série 1399 n'est pas le film 1399.
    var id: String { "\(mediaType.rawValue)-\(tmdbId)" }

    var isSeries: Bool { mediaType == .tv }

    /// Un film encore à l'affiche, glissé dans le deck par le serveur.
    var inTheaters: Bool { source == "theaters" }

    /// La même série, à la saison que range une décision.
    func season(_ listing: TVSeasonListing, nextEpisode: Int? = nil) -> SwipeCard {
        var copy = SwipeCard(
            tmdbId: tmdbId,
            title: title,
            posterPath: listing.posterPath ?? posterPath,
            overview: overview,
            voteAverage: listing.voteAverage ?? voteAverage,
            voteCount: voteCount,
            genreIds: genreIds,
            releaseDate: listing.airDate ?? releaseDate,
            source: source,
            mediaType: mediaType,
            seasonCount: seasonCount,
            season: listing.number,
            originalLanguage: originalLanguage,
            serving: serving
        )
        copy.nextEpisode = nextEpisode
        return copy
    }

    /// Y a-t-il une saga à proposer derrière ce film ?
    var hasSagaToOffer: Bool {
        collectionID != nil && (collectionCount ?? 0) >= 2
    }

    /// Ce que range une décision « vu » ou « à voir » : le film, ou une saison
    /// — la première, sauf si la feuille des saisons en désigne une autre.
    var mediaItem: MediaItem {
        MediaItem(
            tmdbId: tmdbId,
            mediaType: mediaType,
            title: title,
            posterPath: posterPath,
            overview: overview,
            voteAverage: voteAverage,
            voteCount: voteCount,
            genreIds: genreIds,
            releaseDate: releaseDate,
            season: isSeries ? (season ?? 1) : nil,
            seasonCount: seasonCount
        )
    }

    var posterURL: URL? {
        guard let posterPath, !posterPath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w500\(posterPath)")
    }

    var displayYear: String {
        guard let releaseDate, releaseDate.count >= 4 else { return "—" }
        return String(releaseDate.prefix(4))
    }

    /// TMDB rend 0 pour un film que personne n'a noté : c'est une absence,
    /// pas une note, et elle ne s'affiche pas en « 0.0 ».
    var hasRating: Bool { (voteAverage ?? 0) > 0 && (voteCount ?? 1) > 0 }

    /// Formatée dans la langue de l'app : « 8,4 » en français, « 8.4 » en
    /// anglais. `String(format:)` écrivait toujours un point.
    var voteAverageText: String {
        guard hasRating, let voteAverage else { return "—" }
        return voteAverage.formatted(
            .number.precision(.fractionLength(1)).locale(AppLanguage.current.locale)
        )
    }

    /// Payload envoyé à `recordSwipes` — mêmes clés que `setMediaStatus`, plus
    /// `voteCount` que seul le swipe sait renseigner.
    ///
    /// Pour une série, la décision change l'objet : « vu » et « à voir » rangent
    /// une saison (`tv-1399-s1`), « pas vue » écarte la série entière
    /// (`tv-1399`) — le deck n'a jamais demandé une saison.
    func jsonPayload(for decision: SwipeDecision) -> [String: Any] {
        [
            "id": isSeries && decision == .skipped ? id : mediaItem.id,
            "tmdbId": tmdbId,
            "mediaType": mediaType.rawValue,
            "title": title,
            "posterPath": posterPath as Any,
            "overview": overview as Any,
            "voteAverage": voteAverage as Any,
            "voteCount": voteCount as Any,
            "genreIds": genreIds,
            "releaseDate": releaseDate as Any,
            "originalLanguage": originalLanguage as Any,
            "nextEpisode": nextEpisode as Any,
        ]
    }
}

/// Ce que le serveur a dit d'une carte en la servant : sa probabilité d'être
/// vue, ses familles, ce qu'elle venait chercher, et d'où dans le lot.
///
/// L'app ne s'en sert que pour deux choses : choisir une carte de réserve
/// après une série de refus, et le renvoyer avec la décision, pour que le
/// journal du deck dise ce qui a été servi et ce qui en est sorti.
nonisolated struct SwipeServing: Hashable, Sendable, Codable {
    let pSeen: Double?
    let families: [String]
    let kind: String?
    let lotID: String?
    let phase: String?
    let mode: String?
    let position: Int?

    var jsonPayload: [String: Any] {
        [
            "pSeen": pSeen as Any,
            "families": families,
            "kind": kind as Any,
            "lotId": lotID as Any,
            "phase": phase as Any,
            "mode": mode as Any,
            "position": position as Any,
        ]
    }
}

/// D'où vient une décision. Seules celles du deck et de sa réserve disent si
/// le deck sert bien : le serveur n'en compte pas d'autres dans son
/// rendement.
nonisolated enum SwipeVia: String, Sendable, Hashable, Codable {
    case deck
    case reserve
    /// Une mosaïque « lesquels as-tu vus ? ».
    case grid
    /// Une feuille « dans la même veine » ou du réalisateur.
    case sheet
    /// La feuille de saga.
    case saga
}

/// Le verdict porté sur une carte. `skipped` n'est pas un rejet de goût : il dit
/// « je ne l'ai pas vu », ce qui met le film en cooldown et apprend au backend
/// où l'utilisateur n'a pas de vécu.
nonisolated enum SwipeDecision: String, Sendable, Hashable, Codable {
    case seen
    case skipped
    case watchlist
}

/// Une décision en attente d'envoi, gardée telle quelle pour pouvoir être
/// rejouée si le réseau échoue, y compris après un relancement de l'app :
/// `SwipeDecisionQueue` l'écrit sur le disque.
nonisolated struct PendingSwipe: Sendable, Hashable, Codable {
    let card: SwipeCard
    let decision: SwipeDecision
    /// Le double tap sur l'affiche : vu ET adoré. Un modificateur de
    /// `seen`, jamais un quatrième verbe — le serveur garde sa liste fermée.
    let loved: Bool
    /// « Pas aimé », choisi dans le geste. Lui aussi précise un `seen`, et il
    /// exclut le coup de cœur.
    let disliked: Bool
    let via: SwipeVia
    /// Une case laissée vide dans une mosaïque ou une feuille. Le serveur
    /// l'apprend comme un demi-« pas vu », sans rien écrire : personne n'a
    /// rien répondu, et la bibliothèque n'en garde aucune trace.
    let soft: Bool
    /// « J'ai arrêté » sans avoir fini de saison : la série ne doit plus être
    /// proposée. Accompagne un `skipped`.
    var stopped = false
    /// Le numéro de l'envoi, posé par `SwipeDecisionQueue` au départ : si la
    /// réponse se perd et que le paquet repart, le serveur le reconnaît.
    var sentID: String?

    init(
        card: SwipeCard,
        decision: SwipeDecision,
        loved: Bool = false,
        disliked: Bool = false,
        via: SwipeVia = .deck,
        soft: Bool = false
    ) {
        self.card = card
        self.decision = decision
        self.loved = loved && decision == .seen
        self.disliked = disliked && !loved && decision == .seen
        self.via = via
        self.soft = soft && decision == .skipped
    }

    /// `disliked` est arrivé après les autres : une file écrite sur le disque
    /// par une version antérieure ne le porte pas. Exigé, il aurait fait
    /// échouer la lecture de toute la file, et perdre les films en attente.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            card: try values.decode(SwipeCard.self, forKey: .card),
            decision: try values.decode(SwipeDecision.self, forKey: .decision),
            loved: try values.decode(Bool.self, forKey: .loved),
            disliked: try values.decodeIfPresent(Bool.self, forKey: .disliked) ?? false,
            via: try values.decode(SwipeVia.self, forKey: .via),
            soft: try values.decode(Bool.self, forKey: .soft)
        )
        stopped = try values.decodeIfPresent(Bool.self, forKey: .stopped) ?? false
    }

    /// Le film a reçu un avis, dans un sens ou dans l'autre.
    var isJudged: Bool { loved || disliked }

    var jsonPayload: [String: Any] {
        var payload: [String: Any] = [
            "decision": decision.rawValue,
            "loved": loved,
            "disliked": disliked,
            "via": via.rawValue,
            "soft": soft,
            "stopped": stopped,
            "item": card.jsonPayload(for: decision),
        ]
        if let sentID { payload["sentId"] = sentID }
        if let serving = card.serving {
            payload["log"] = serving.jsonPayload
        }
        return payload
    }
}
