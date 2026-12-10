//
//  Suggestion.swift
//  Cinechill_iOS
//

import Foundation

/// Un film recommandé par quelqu'un qu'on suit, en attente de réponse.
///
/// Le nom évite délibérément « Recommendation » : `BackendRecommendationClient`
/// porte déjà ce mot pour les appels du serveur. Deux concepts sans rapport
/// sous un même mot rendraient le code illisible.
nonisolated struct Suggestion: Identifiable, Hashable, Sendable {
    /// `{fromUid}_{itemId}` — déterministe, ce qui rend « déjà recommandé »
    /// vérifiable sans requête côté serveur.
    let id: String
    let fromUid: String
    let fromHandle: String?
    let fromDisplayName: String
    let fromAvatarURL: URL?
    let item: MediaItem
    let createdAt: Date

    var senderInitial: String {
        guard let first = fromDisplayName.first else { return "?" }
        return String(first).uppercased()
    }
}

extension Suggestion {
    /// Décode un document `users/{uid}/suggestions`. Renvoie `nil` si le film
    /// ou l'expéditeur manquent — une recommandation à moitié lisible ne peut
    /// pas être présentée comme un choix à trancher.
    init?(id: String, data: [String: Any]) {
        guard
            let fromUid = data["fromUid"] as? String,
            let itemData = data["item"] as? [String: Any],
            let tmdbId = itemData["tmdbId"] as? Int,
            let mediaTypeRaw = itemData["mediaType"] as? String,
            let mediaType = MediaType(rawValue: mediaTypeRaw),
            let title = itemData["title"] as? String
        else {
            return nil
        }

        self.id = id
        self.fromUid = fromUid
        self.fromHandle = data["fromHandle"] as? String
        // Un nom vide se rabat sur le pseudo, puis sur « Quelqu'un ».
        let name = [data["fromDisplayName"] as? String, data["fromHandle"] as? String]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        self.fromDisplayName = name ?? String(localized: "Quelqu'un", bundle: .app)
        self.fromAvatarURL = PublicProfile.trustedAvatarURL(data["fromAvatarURL"])
        // Une saison recommandée se reconnaît à son identifiant (`tv-1399-s2`),
        // comme dans `NotificationItem.mediaItem` : sans elle, l'affiche
        // ouvrait la série entière.
        var season: Int?
        if mediaType == .tv, let itemID = itemData["id"] as? String,
           let marker = itemID.range(of: "-s", options: .backwards) {
            season = Int(itemID[marker.upperBound...])
        }
        self.item = MediaItem(
            tmdbId: tmdbId,
            mediaType: mediaType,
            title: title,
            posterPath: itemData["posterPath"] as? String,
            overview: itemData["overview"] as? String,
            voteAverage: itemData["voteAverage"] as? Double,
            voteCount: nil,
            genreIds: itemData["genreIds"] as? [Int] ?? [],
            releaseDate: itemData["releaseDate"] as? String,
            season: season
        )
        self.createdAt = (data["createdAt"] as? Date) ?? .distantPast
    }
}

/// Une plateforme, et ce qu'elle peut recevoir pour un film donné.
///
/// L'état arrive du serveur avec la liste, pas après coup : c'est ce qui
/// permet de désactiver la ligne au lieu d'échouer à l'envoi. Le client ne
/// voit jamais la galerie d'autrui, seulement ces deux booléens.
nonisolated struct SuggestionTarget: Identifiable, Hashable, Sendable {
    let id: String
    let handle: String?
    let displayName: String
    let avatarURL: URL?
    let alreadySeen: Bool
    let alreadySuggested: Bool
    let suggestedAt: Date?

    /// Ni déjà vu, ni déjà recommandé : la seule combinaison sélectionnable.
    var canReceive: Bool { !alreadySeen && !alreadySuggested }

    var initial: String {
        guard let first = displayName.first else { return "?" }
        return String(first).uppercased()
    }

    /// La raison affichée sous le nom quand la ligne est bloquée — jamais un
    /// message générique, toujours l'état exact.
    var blockedReason: String? {
        if alreadySeen { return String(localized: "A déjà vu ce film", bundle: .app) }
        guard alreadySuggested else { return nil }
        guard let suggestedAt else { return String(localized: "Déjà recommandé", bundle: .app) }
        // La date suit la langue choisie dans l'app : « 4 août » ici,
        // « August 4 » ailleurs — ce qu'un `dateFormat` fixe ne sait pas faire.
        let date = suggestedAt.formatted(.dateTime.day().month(.wide).locale(AppLanguage.current.locale))
        return String(localized: "Déjà recommandé le \(date)", bundle: .app)
    }
}

/// Une recommandation à laquelle on a répondu, gardée 48 heures dans le
/// panneau des notifications.
///
/// Le serveur supprime la recommandation dès la réponse : sans cette trace,
/// la ligne disparaissait sous le doigt et l'on ne pouvait plus vérifier ce
/// qu'on avait fait. La trace vit sur l'appareil (`UserDefaults`), par compte.
nonisolated struct AnsweredSuggestion: Identifiable, Hashable, Sendable, Codable {
    enum Outcome: String, Hashable, Sendable, Codable {
        /// Acceptée, et le film est entré en watchlist.
        case added
        /// Acceptée, mais le film était déjà vu : rien n'a bougé.
        case alreadySeen
        case declined
    }

    let id: String
    let fromDisplayName: String
    let outcome: Outcome
    /// L'heure de la recommandation : la ligne garde sa place dans le panneau.
    let createdAt: Date
    /// L'heure de la réponse : la ligne part 48 heures après.
    let answeredAt: Date
    let tmdbId: Int
    /// Un booléen plutôt que `MediaType` : la conformance `Codable` de ce
    /// dernier appartient au main actor, et ce type ne l'est pas.
    let isSeries: Bool
    let title: String
    let posterPath: String?
    let releaseDate: String?
    let season: Int?

    init(_ suggestion: Suggestion, outcome: Outcome, answeredAt: Date) {
        id = suggestion.id
        fromDisplayName = suggestion.fromDisplayName
        self.outcome = outcome
        createdAt = suggestion.createdAt
        self.answeredAt = answeredAt
        tmdbId = suggestion.item.tmdbId
        isSeries = suggestion.item.mediaType == .tv
        title = suggestion.item.title
        posterPath = suggestion.item.posterPath
        releaseDate = suggestion.item.releaseDate
        season = suggestion.item.season
    }

    /// De quoi ouvrir la fiche ; elle recharge le reste en s'ouvrant.
    var item: MediaItem {
        MediaItem(
            tmdbId: tmdbId,
            mediaType: isSeries ? .tv : .movie,
            title: title,
            posterPath: posterPath,
            overview: nil,
            voteAverage: nil,
            voteCount: nil,
            genreIds: [],
            releaseDate: releaseDate,
            season: season
        )
    }
}
