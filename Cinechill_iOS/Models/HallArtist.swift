//
//  HallArtist.swift
//  Cinechill_iOS
//

import Foundation

/// Ce qu'on retient d'une personne : un réalisateur se compte en films
/// réalisés, un acteur en rôles.
nonisolated enum ArtistRole: String, Sendable {
    case director
    case actor
}

/// Un acteur ou un réalisateur.
nonisolated struct HallArtist: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let profilePath: String?
    let role: ArtistRole
    /// TMDB sait si c'est une femme ; sinon on écrit au masculin.
    let isWoman: Bool

    /// « Réalisatrice », « Acteur ».
    var job: String {
        switch (role, isWoman) {
        case (.director, false): String(localized: "Réalisateur", bundle: .app)
        case (.director, true): String(localized: "Réalisatrice", bundle: .app)
        case (.actor, false): String(localized: "Acteur", bundle: .app)
        case (.actor, true): String(localized: "Actrice", bundle: .app)
        }
    }

    /// « De Denis Villeneuve », « Avec Viola Davis ».
    var credit: String {
        guard role == .director else { return String(localized: "Avec \(name)", bundle: .app) }
        // « D'Ari Aster », mais « De Yórgos Lánthimos » : l'élision suit le son.
        let first = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).prefix(1)
        return "aeiou".contains(first) && !first.isEmpty
            ? String(localized: "D'\(name)", bundle: .app)
            : String(localized: "De \(name)", bundle: .app)
    }
}

/// Un titre qui compte dans la filmographie : un film, ou une série et ses
/// saisons sorties.
nonisolated struct CountedTitle: Hashable, Sendable {
    let mediaType: MediaType
    let tmdbId: Int
    /// Zéro pour un film.
    let seasons: Int

    /// Les entrées de galerie qu'il faut pour l'avoir vu en entier.
    var entryIDs: [String] {
        guard mediaType == .tv else { return ["movie-\(tmdbId)"] }
        guard seasons > 0 else { return [] }
        return (1 ... seasons).map { "tv-\(tmdbId)-s\($0)" }
    }

    /// De 0 à 1. Une série se remplit saison par saison.
    func fraction(in library: Set<String>) -> Double {
        let ids = entryIDs
        guard !ids.isEmpty else { return 0 }
        return Double(ids.count(where: library.contains)) / Double(ids.count)
    }
}

/// Où l'on en est d'une filmographie, et de l'entrée dans le hall of fame.
///
/// On entre quand on a vu la moitié des films, trois au moins. Aucun plafond :
/// le hall se mérite (décision du 17 décembre 2026). Le serveur a la même
/// règle (`needed`, dans `hall-of-fame.ts`) : les deux se changent ensemble.
nonisolated struct ArtistProgress: Hashable, Sendable {
    /// Trois films manquants au plus : l'artiste est annoncé « bientôt ».
    static let nearLimit = 3
    private static let minimumSeen = 3

    let seen: Int
    let total: Int
    /// Les titres vus, une série à moitié vue comptant pour moitié.
    private let weight: Double
    /// Des séries dans le lot : on dit alors « titres » et non « films ».
    let hasSeries: Bool

    init(_ titles: [CountedTitle], in library: Set<String>) {
        let fractions = titles.map { $0.fraction(in: library) }
        seen = fractions.count { $0 >= 1 }
        total = titles.count
        weight = fractions.reduce(0, +)
        hasSeries = titles.contains { $0.mediaType == .tv }
    }

    /// La part de la barre, une fois entré.
    var fraction: Double { total > 0 ? weight / Double(total) : 0 }
    var left: Int { total - seen }
    var isComplete: Bool { total > 0 && seen == total }

    // MARK: L'entrée

    /// Films vus à partir desquels l'artiste entre.
    var need: Int { max(Self.minimumSeen, (total + 1) / 2) }
    /// Films à voir avant son entrée. Zéro : la moitié est vue.
    var remaining: Int { max(0, need - seen) }
    var hasEarnedEntry: Bool { seen >= need }
    /// Un artiste de deux films n'en aura jamais trois de vus.
    var canEnter: Bool { total >= need }
    var isNear: Bool { canEnter && seen > 0 && (1 ... Self.nearLimit).contains(remaining) }
    /// La part de la barre, avant l'entrée : pleine le jour où il entre.
    var entryFraction: Double { min(1, weight / Double(need)) }

    /// « 4 films vus ». Avant l'entrée on dit toujours « films », séries
    /// comprises : c'est le mot de la règle.
    var seenText: String {
        switch seen {
        case 0: String(localized: "Aucun film vu", bundle: .app)
        case 1: String(localized: "1 film vu", bundle: .app)
        default: String(localized: "\(seen) films vus", bundle: .app)
        }
    }

    /// « Encore 3 films », ou « 5 films à voir » quand on n'en a vu aucun.
    var remainingText: String {
        if seen == 0 { return String(localized: "\(remaining) films à voir", bundle: .app) }
        return remaining == 1
            ? String(localized: "Encore 1 film", bundle: .app)
            : String(localized: "Encore \(remaining) films", bundle: .app)
    }

    /// « Encore 3 films avant son entrée dans ton hall of fame ».
    var entryText: String {
        if seen == 0 { return String(localized: "\(remaining) films à voir avant son entrée dans ton hall of fame", bundle: .app) }
        return remaining == 1
            ? String(localized: "Encore 1 film avant son entrée dans ton hall of fame", bundle: .app)
            : String(localized: "Encore \(remaining) films avant son entrée dans ton hall of fame", bundle: .app)
    }

    /// « 13 films en tout ».
    var totalText: String {
        hasSeries
            ? String(localized: "\(total) films et séries en tout", bundle: .app)
            : String(localized: "\(total) films en tout", bundle: .app)
    }

    /// « Encore 6 à voir », une fois entré.
    var leftText: String {
        if isComplete {
            return hasSeries
                ? String(localized: "Tu as vu tous ses titres", bundle: .app)
                : String(localized: "Tu as vu tous ses films", bundle: .app)
        }
        return String(localized: "Encore \(left) à voir", bundle: .app)
    }

    /// « 8 sur 11 », sous un petit portrait.
    var shortText: String { String(localized: "\(seen) sur \(total)", bundle: .app) }

    /// « 8 films vus sur 11 ».
    var text: String {
        switch (seen, hasSeries) {
        case (0, false): String(localized: "Aucun film vu sur \(total)", bundle: .app)
        case (0, true): String(localized: "Aucun titre vu sur \(total)", bundle: .app)
        case (1, false): String(localized: "1 film vu sur \(total)", bundle: .app)
        case (1, true): String(localized: "1 titre vu sur \(total)", bundle: .app)
        case (_, false): String(localized: "\(seen) films vus sur \(total)", bundle: .app)
        case (_, true): String(localized: "\(seen) titres vus sur \(total)", bundle: .app)
        }
    }
}

/// Un film qui vient de sortir ou qui va sortir.
nonisolated struct ArtistRelease: Identifiable, Hashable, Sendable {
    let item: MediaItem
    let inTheaters: Bool
    let isOut: Bool

    var id: String { item.id }
    var date: String { item.releaseDate ?? "" }

    /// « Au cinéma le 16 déc. », « Au cinéma aujourd'hui ».
    var text: String {
        if date == TVDate.today {
            return inTheaters
                ? String(localized: "Au cinéma aujourd'hui", bundle: .app)
                : String(localized: "En streaming aujourd'hui", bundle: .app)
        }
        let day = TVDate.releaseDay(date)
        if isOut { return String(localized: "Sorti le \(day)", bundle: .app) }
        return inTheaters
            ? String(localized: "Au cinéma le \(day)", bundle: .app)
            : String(localized: "En streaming le \(day)", bundle: .app)
    }
}

/// Un artiste dans le hall, avec de quoi compter ses films vus.
nonisolated struct HallEntry: Identifiable, Hashable, Sendable {
    let artist: HallArtist
    /// Son entrée n'a pas encore été fêtée.
    var isNew = false
    let titles: [CountedTitle]
    let releases: [ArtistRelease]

    var id: Int { artist.id }

    /// Le film sorti depuis moins d'un mois qui n'est pas encore vu.
    func unseenRelease(in library: Set<String>) -> ArtistRelease? {
        releases.last { $0.isOut && !library.contains($0.item.id) }
    }

    var nextRelease: ArtistRelease? { releases.first { !$0.isOut } }
}

/// Quelqu'un à qui il manque trois films au plus pour entrer dans le hall.
nonisolated struct NearArtist: Identifiable, Hashable, Sendable {
    let artist: HallArtist
    let titles: [CountedTitle]

    var id: Int { artist.id }
}

/// Le hall tel que le serveur le rend.
nonisolated struct HallSnapshot: Sendable {
    var entries: [HallEntry] = []
    /// Du plus près d'entrer au plus loin.
    var near: [NearArtist] = []
    /// Ceux qu'on a choisi de ne pas afficher.
    var hidden: Set<Int> = []
    /// Des films n'ont pas pu être passés en revue : on relira bientôt.
    var isPartial = false
}

/// Des entrées à fêter ensemble, sur un seul écran.
nonisolated struct HallCelebration: Identifiable, Hashable, Sendable {
    let entries: [HallEntry]
    var id: [Int] { entries.map(\.id) }
}

/// Une réponse de la recherche d'artistes.
nonisolated struct ArtistResult: Identifiable, Hashable, Sendable {
    let artist: HallArtist
    let popularity: Double
    /// Trois titres au plus, ceux pour lesquels on connaît la personne.
    let knownFor: [MediaItem]

    var id: Int { artist.id }
}

/// Une ligne de la page d'un artiste.
nonisolated struct ArtistCredit: Identifiable, Hashable, Sendable {
    enum Standing: Hashable, Sendable {
        /// Sorti, il entre dans le compte.
        case counted
        /// Il y entrera à sa sortie.
        case upcoming
        /// Court métrage, documentaire, apparition : montré, pas compté.
        case other
    }

    let item: MediaItem
    let character: String?
    let standing: Standing
    /// La date est celle de la sortie en France.
    let hasFrenchDate: Bool
    let inTheaters: Bool
    let seasons: Int

    var id: String { item.id }

    var title: CountedTitle {
        CountedTitle(mediaType: item.mediaType, tmdbId: item.tmdbId, seasons: seasons)
    }
}

/// La page d'un artiste : lui, et tout ce qu'il a fait, du plus récent au plus
/// ancien.
nonisolated struct ArtistPage: Sendable {
    let artist: HallArtist
    let credits: [ArtistCredit]

    var counted: [CountedTitle] {
        credits.filter { $0.standing == .counted }.map(\.title)
    }
}
