//
//  PublicProfile.swift
//  Cinechill_iOS
//

import Foundation

/// Ce qu'un autre utilisateur voit de vous — « Le Hall ».
///
/// Volontairement disjoint de `UserProfileStore`, qui ne connaît que le compte
/// courant et ses données locales : ici, tout vient de `publicProfiles/{uid}`
/// et rien n'est modifiable depuis cet écran. La watchlist n'y figure pas, et
/// c'est une décision de conception, pas un oubli : ce qu'on a l'intention de
/// voir est une note à soi-même, pas une déclaration publique.
nonisolated struct PublicProfile: Identifiable, Hashable, Sendable {
    /// L'uid Firebase — l'identité qui sert à suivre et à recommander.
    let id: String
    /// Le pseudo tel que saisi, avec sa casse d'origine.
    let handle: String
    let displayName: String
    let avatarURL: URL?
    /// L'identifiant du badge choisi comme signature, s'il y en a un.
    let badgeSignature: String?
    let followerCount: Int
    let followingCount: Int
    let galleryCount: Int

    /// Les initiales servent d'avatar de repli — jamais une silhouette
    /// générique, qui rendrait toutes les lignes d'une liste identiques.
    var initials: String {
        let source = displayName.isEmpty ? handle : displayName
        guard let first = source.first else { return "?" }
        return String(first).uppercased()
    }

    var handleDisplay: String { "@\(handle)" }
}

/// Une page de la liste de tous les profils.
nonisolated struct ProfilePage: Sendable {
    let profiles: [PublicProfile]
    /// D'où reprendre, ou rien quand on les a tous.
    let next: ProfileCursor?
}

/// Le dernier profil lu par le serveur, rendu tel quel pour avoir la suite.
nonisolated struct ProfileCursor: Codable, Hashable, Sendable {
    let count: Int
    let uid: String
}

/// Une affiche de la galerie d'autrui — chemin et titre, rien d'autre. Ce
/// n'est pas une entrée de galerie : le serveur n'en renvoie qu'un aperçu.
nonisolated struct PublicPoster: Identifiable, Hashable, Sendable {
    let posterPath: String?
    let title: String
    /// Le film, pour ouvrir sa fiche. `nil` si le serveur ne donne pas son
    /// identifiant (version antérieure au 10 déc. 2026) : l'affiche reste
    /// alors une simple image.
    var item: MediaItem?

    var id: String { (posterPath ?? "") + title }
}

/// Le profil public complété de quoi décider de suivre quelqu'un.
///
/// Les agrégats viennent du serveur : la galerie d'autrui n'est jamais lue
/// depuis le client, les règles Firestore l'interdisent. On reçoit une
/// répartition et douze affiches, pas une collection.
/// Un film de la galerie de quelqu'un d'autre, tel que `getPublicGallery`
/// le rend. Toujours un film : les séries ne sortent pas du compte.
nonisolated struct PublicGalleryFilm: Hashable, Sendable {
    let tmdbId: Int
    let title: String
    let posterPath: String?
    let voteAverage: Double?
    let genreIds: [Int]
    let releaseDate: String?
    let addedAt: Date?
    let isLoved: Bool
}

nonisolated struct PublicProfileDetail: Hashable, Sendable {
    let profile: PublicProfile
    let genres: [GenreShare]
    let posters: [PublicPoster]
    /// `nil` tant que le serveur n'a pas toutes les durées.
    var watchTime: WatchTime?
    /// Les acteurs et les réalisateurs de son hall of fame, sans chiffres.
    var hallOfFame: [CastPerson] = []
    /// Son top 10, dans l'ordre.
    var topFilms: [MediaItem] = []
    /// Les films que « Sa galerie » montre : ni les séries, ni ceux qu'il n'a
    /// pas aimés. `nil` avec un serveur antérieur.
    var filmCount: Int?
}

/// Parmi mes films, ceux qu'il ne sert à rien de recommander à quelqu'un.
nonisolated struct FriendFilms: Decodable, Sendable {
    var seen: Set<String> = []
    var suggested: Set<String> = []
}

extension PublicProfile {
    /// Les hôtes d'où l'app accepte de charger un avatar : les photos de
    /// compte Google, le stockage de l'app, TMDB.
    ///
    /// Un avatar s'affiche chez tous ceux qui croisent le profil, dans la
    /// recherche, les listes d'abonnés, les notifications. Une URL vers
    /// n'importe quel serveur donnait à son propriétaire l'adresse IP et
    /// l'heure de passage de chacun, et pouvait servir une image piégée.
    /// Les règles Firestore ne laissent plus écrire ce champ ; ce filtre
    /// couvre les valeurs écrites avant, et toute route qu'on aurait oubliée.
    nonisolated private static let avatarHosts = [
        "googleusercontent.com", "firebasestorage.googleapis.com", "image.tmdb.org",
    ]

    /// Le nom à afficher : le nom choisi, sinon le pseudo, sinon « Sans nom ».
    /// Une chaîne vide n'est pas un nom : avec `??` seul, un `displayName` vide
    /// donnait une ligne blanche dans les listes.
    nonisolated static func nameOrHandle(_ displayName: String?, _ handle: String?) -> String {
        for candidate in [displayName, handle] {
            if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return String(localized: "Sans nom", bundle: .app)
    }

    /// Une URL d'avatar en `https` sur un hôte connu, ou rien.
    nonisolated static func trustedAvatarURL(_ raw: Any?) -> URL? {
        guard let string = raw as? String,
              let url = URL(string: string),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              avatarHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { return nil }
        return url
    }

    /// Décode un document `publicProfiles`. Renvoie `nil` si l'identité de base
    /// manque : un profil sans pseudo n'est pas affichable, et vaut mieux être
    /// absent de la liste qu'y figurer en blanc.
    init?(id: String, data: [String: Any]) {
        guard let handle = data["handle"] as? String, !handle.isEmpty else {
            return nil
        }
        self.id = id
        self.handle = handle
        self.displayName = PublicProfile.nameOrHandle(data["displayName"] as? String, handle)
        self.avatarURL = PublicProfile.trustedAvatarURL(data["avatarURL"])
        self.badgeSignature = data["badgeSignature"] as? String
        self.followerCount = (data["followerCount"] as? Int) ?? 0
        self.followingCount = (data["followingCount"] as? Int) ?? 0
        self.galleryCount = (data["galleryCount"] as? Int) ?? 0
    }
}
