//
//  WatchlistPlan.swift
//  Cinechill_iOS
//

import Foundation

/// Le temps qu'on a devant soi — la première question qu'on se pose vraiment
/// devant sa watchlist, et celle qui élimine le plus de candidats.
enum TimeBudget: String, CaseIterable, Identifiable {
    case any
    case short
    case medium
    case long

    var id: String { rawValue }

    /// Cinq minutes de tolérance : un film d'1 h 34 rentre dans « 1 h 30 »,
    /// l'exclure serait absurde.
    var maxMinutes: Int? {
        switch self {
        case .any: nil
        case .short: 95
        case .medium: 125
        case .long: 155
        }
    }

    var label: String {
        switch self {
        case .any: String(localized: "Peu importe", bundle: .app)
        case .short: String(localized: "1 h 30", bundle: .app)
        case .medium: String(localized: "2 h", bundle: .app)
        case .long: String(localized: "2 h 30", bundle: .app)
        }
    }
}

/// Comment la watchlist se range. La priorité est l'ordre de départ : ce qui
/// part bientôt d'abord, puis ce qu'on peut lancer.
enum WatchlistAxis: String, CaseIterable, Identifiable {
    case priority, platform, genre, length, rating

    var id: String { rawValue }

    var label: String {
        switch self {
        case .priority: String(localized: "Priorité", bundle: .app)
        case .platform: String(localized: "Plateforme", bundle: .app)
        case .genre: String(localized: "Genre", bundle: .app)
        case .length: String(localized: "Durée", bundle: .app)
        case .rating: String(localized: "Note", bundle: .app)
        }
    }
}

/// Une entrée de watchlist, complétée par ce que seul `enrichCandidates` sait :
/// durée, plateformes, bande-annonce.
struct WatchlistItem: Identifiable, Hashable {
    let entry: WatchlistEntry
    /// La durée d'un film, ou celle d'un épisode pour une saison : c'est le
    /// temps d'une soirée, et c'est lui que le budget compare.
    let runtimeMinutes: Int?
    let providerIDs: [Int]
    let trailerKey: String?
    /// Épisodes sortis, à jour — une saison en cours de diffusion change de
    /// semaine en semaine. `nil` pour un film.
    var airedEpisodes: Int? = nil
    /// Date du prochain épisode à sortir, pour une saison qui l'attend.
    var nextAirDate: String? = nil
    /// Le nombre d'épisodes de la saison, rafraîchi ou rangé. `nil` pour un
    /// film, ou quand TMDB n'a répondu ni à l'écriture ni depuis.
    var episodes: Int? = nil

    /// Faux tant que le serveur n'a pas répondu : une liste de plateformes vide
    /// ne veut alors pas dire que le film n'est nulle part.
    var knowsProviders = true

    /// L'identité de bibliothèque, et non `tmdbId` : deux saisons d'une même
    /// série partagent leur `tmdbId`, et une série peut porter celui d'un film.
    var id: String { entry.id }

    /// L'épisode à lancer est le dernier de la saison. `nil` quand le nombre
    /// d'épisodes est inconnu : `WatchlistEntry.isOnLastEpisode` répondait
    /// alors oui, et « Je le regarde » rangeait toute la saison.
    var isOnLastEpisode: Bool? {
        guard let episodes, episodes > 0 else { return nil }
        return entry.episodeToPlay >= episodes
    }

    /// L'épisode à lancer n'est pas encore sorti : la ligne ne se lance pas ce
    /// soir, quoi que dise sa plateforme.
    var isAwaitingEpisode: Bool {
        entry.isSeason && SeasonFacts.isAwaiting(
            episode: entry.episodeToPlay, aired: airedEpisodes, nextAirDate: nextAirDate
        )
    }

    func isAvailable(on preferred: Set<Int>) -> Bool {
        guard !preferred.isEmpty else { return false }
        return providerIDs.contains { preferred.contains($0) }
    }

    var runtimeText: String? {
        guard let runtimeMinutes, runtimeMinutes > 0 else { return nil }
        let hours = runtimeMinutes / 60
        let minutes = runtimeMinutes % 60
        return hours > 0
            ? String(localized: "\(hours) h \(String(format: "%02d", minutes))", bundle: .app)
            : String(localized: "\(minutes) min", bundle: .app)
    }

    var trailerURL: URL? {
        guard let trailerKey, !trailerKey.isEmpty else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(trailerKey)")
    }
}

/// Les groupes de la file. L'ordre n'est pas chronologique mais actionnable :
/// ce qui part bientôt d'abord, puis ce qui vient d'un ami, puis ce qu'on peut
/// lancer maintenant.
///
/// `recommended` est un **statut temporaire, pas une catégorie** : la
/// provenance et la disponibilité sont deux axes différents, et les mélanger
/// durablement casserait le groupement. Un film recommandé quitte ce groupe
/// dès qu'il est vu — la provenance, elle, reste attachée à l'entrée.
struct WatchlistGroup: Identifiable, Hashable {
    enum Kind: String {
        /// Quatorze jours ou moins avant de quitter la liste. L'urgence passe
        /// avant la provenance et la plateforme, que la ligne dit toujours.
        case leaving
        case recommended
        /// Mis de côté depuis une vidéo TikTok.
        case social
        /// Aucune plateforme déclarée : ni « sur tes plateformes » ni « sur
        /// d'autres » n'est vrai, les films récents sont simplement à voir.
        case undeclared
        case available
        case elsewhere
        /// Les plateformes n'ont pas encore été lues : dire « ailleurs »
        /// serait faux, et le film changerait de groupe sous les yeux.
        case unread
        /// Une saison dont l'épisode à lancer n'est pas sorti. Ce n'est pas un
        /// état de la saison mais une disponibilité, au même titre que « sur
        /// d'autres plateformes » : on ne peut pas la lancer ce soir.
        case awaiting
        /// Ajoutés il y a plus de trois mois, pour les seules entrées sans
        /// échéance. Les autres partent d'elles-mêmes.
        case dormant
    }

    let id: String
    let title: String
    /// `nil` quand la liste n'est pas rangée par priorité.
    let kind: Kind?
    let items: [WatchlistItem]

    init(kind: Kind, items: [WatchlistItem]) {
        id = kind.rawValue
        title = Self.title(of: kind)
        self.kind = kind
        self.items = items
    }

    init(id: String, title: String, items: [WatchlistItem]) {
        self.id = id
        self.title = title
        kind = nil
        self.items = items
    }

    static func title(of kind: Kind) -> String {
        switch kind {
        case .leaving: String(localized: "Ils partent bientôt", bundle: .app)
        case .recommended: String(localized: "Recommandés par tes amis", bundle: .app)
        case .social: String(localized: "Vus sur TikTok", bundle: .app)
        case .undeclared: String(localized: "À voir", bundle: .app)
        case .available: String(localized: "Sur tes plateformes", bundle: .app)
        case .elsewhere: String(localized: "Sur d'autres plateformes", bundle: .app)
        case .unread: String(localized: "Plateforme pas encore connue", bundle: .app)
        case .awaiting: String(localized: "L'épisode n'est pas sorti", bundle: .app)
        case .dormant: String(localized: "Ajoutés il y a plus de 3 mois", bundle: .app)
        }
    }
}

/// La proposition du soir, et la raison de ce choix — écrite noir sur blanc,
/// parce qu'une suggestion sans justification ne se distingue pas d'un tirage
/// au sort.
struct TonightPick: Hashable {
    let item: WatchlistItem
    /// Rempli quand le film part bientôt : la carte le dit, et offre de le
    /// garder.
    var deadline: WatchlistExpiry? = nil
    /// `nil` quand l'échéance suffit à expliquer le choix.
    let reason: String?
}
