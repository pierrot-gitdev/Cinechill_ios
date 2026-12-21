//
//  OnboardingFilms.swift
//  Cinechill_iOS
//

import Foundation
import UIKit

/// Un film montré par l'onboarding. Rien n'est écrit nulle part : ni la
/// bibliothèque ni Firestore ne voient ces films.
nonisolated struct OnboardingFilm: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let year: Int
    let genre: String
    let posterPath: String
    var runtimeMinutes: Int?

    /// La taille du mur et de la carte de démonstration : à 3x, une affiche
    /// d'un tiers d'écran demande à peine plus de 342 pixels de large.
    var posterURL: URL? { URL(string: "https://image.tmdb.org/t/p/w342\(posterPath)") }

    /// L'affiche embarquée dans l'app (`Onboarding/onboarding-<id>`). Le mur
    /// de l'accueil est le tout premier écran : téléchargées à son ouverture,
    /// juste après l'inscription et sur un réseau lent, les affiches
    /// arrivaient après lui, et il restait noir.
    var bundledPoster: UIImage? { UIImage(named: "onboarding-\(id)") }

    /// La carte de Découvrir, pour l'écran des gestes : la vraie, pas une
    /// imitation. Elle ne passe jamais par le deck.
    var swipeCard: SwipeCard {
        SwipeCard(
            tmdbId: id,
            title: title,
            posterPath: posterPath,
            overview: nil,
            voteAverage: nil,
            voteCount: nil,
            genreIds: [],
            releaseDate: "\(year)-01-01",
            source: "onboarding"
        )
    }
}

/// Des films que presque tout le monde a vus, sur cinq décennies.
///
/// Les chemins d'affiche ont été vérifiés un à un sur le serveur d'images de
/// TMDB le 11 octobre 2026. Tout est calculé, jamais `static let` : les titres
/// et les genres se traduisent, et une valeur statique figerait la langue du
/// premier affichage.
enum OnboardingFilms {
    static var interstellar: OnboardingFilm {
        OnboardingFilm(id: 157336, title: String(localized: "Interstellar", bundle: .app), year: 2014,
                       genre: String(localized: "Science-fiction", bundle: .app), posterPath: "/gEU2QniE6E77NI6lCU6MxlNBvIx.jpg")
    }

    static var inception: OnboardingFilm {
        OnboardingFilm(id: 27205, title: String(localized: "Inception", bundle: .app), year: 2010,
                       genre: String(localized: "Science-fiction", bundle: .app), posterPath: "/oYuLEt3zVCKq57qu2F8dT7NIa6f.jpg",
                       runtimeMinutes: 148)
    }

    static var lordOfTheRings: OnboardingFilm {
        OnboardingFilm(id: 120, title: String(localized: "Le Seigneur des anneaux : La Communauté de l'anneau", bundle: .app), year: 2001,
                       genre: String(localized: "Aventure", bundle: .app), posterPath: "/6oom5QYQ2yQTMJIbnvbkBL9cHo6.jpg")
    }

    static var matrix: OnboardingFilm {
        OnboardingFilm(id: 603, title: String(localized: "Matrix", bundle: .app), year: 1999,
                       genre: String(localized: "Science-fiction", bundle: .app), posterPath: "/f89U3ADr1oiB1s9GkdPOEpXUk5H.jpg")
    }

    static var titanic: OnboardingFilm {
        OnboardingFilm(id: 597, title: String(localized: "Titanic", bundle: .app), year: 1997,
                       genre: String(localized: "Romance", bundle: .app), posterPath: "/9xjZS2rlVxm8SFx8kPC3aIGCOYQ.jpg")
    }

    static var pulpFiction: OnboardingFilm {
        OnboardingFilm(id: 680, title: String(localized: "Pulp Fiction", bundle: .app), year: 1994,
                       genre: String(localized: "Policier", bundle: .app), posterPath: "/d5iIlFn5s0ImszYzBPb8JPIfbXD.jpg")
    }

    static var lionKing: OnboardingFilm {
        OnboardingFilm(id: 8587, title: String(localized: "Le Roi lion", bundle: .app), year: 1994,
                       genre: String(localized: "Animation", bundle: .app), posterPath: "/sKCr78MXSLixwmZ8DyJLrpMsd15.jpg")
    }

    static var godfather: OnboardingFilm {
        OnboardingFilm(id: 238, title: String(localized: "Le Parrain", bundle: .app), year: 1972,
                       genre: String(localized: "Drame", bundle: .app), posterPath: "/3bhkrj58Vtu7enYsRolD1fZdja1.jpg")
    }

    static var dune: OnboardingFilm {
        OnboardingFilm(id: 438631, title: String(localized: "Dune", bundle: .app), year: 2021,
                       genre: String(localized: "Science-fiction", bundle: .app), posterPath: "/d5NXSklXo0qyIYkgV94XAgMIckC.jpg")
    }

    static var parasite: OnboardingFilm {
        OnboardingFilm(id: 496243, title: String(localized: "Parasite", bundle: .app), year: 2019,
                       genre: String(localized: "Thriller", bundle: .app), posterPath: "/7IiTTgloJzvGI1TAYymCfbfl3vT.jpg")
    }

    static var jurassicPark: OnboardingFilm {
        OnboardingFilm(id: 329, title: String(localized: "Jurassic Park", bundle: .app), year: 1993,
                       genre: String(localized: "Aventure", bundle: .app), posterPath: "/oU7Oq2kFAAlGqbU4VoAE36g4hoI.jpg")
    }

    static var backToTheFuture: OnboardingFilm {
        OnboardingFilm(id: 105, title: String(localized: "Retour vers le futur", bundle: .app), year: 1985,
                       genre: String(localized: "Aventure", bundle: .app), posterPath: "/vN5B5WgYscRGcQpVhHl6p9DDTP0.jpg")
    }

    static var fightClub: OnboardingFilm {
        OnboardingFilm(id: 550, title: String(localized: "Fight Club", bundle: .app), year: 1999,
                       genre: String(localized: "Drame", bundle: .app), posterPath: "/pB8BM7pdSp6B6Ih7QZ4DrQ3PmJK.jpg")
    }

    static var forrestGump: OnboardingFilm {
        OnboardingFilm(id: 13, title: String(localized: "Forrest Gump", bundle: .app), year: 1994,
                       genre: String(localized: "Drame", bundle: .app), posterPath: "/arw2vcBveWOVZr6pxd9XTd1TdQa.jpg")
    }

    /// Le mur de l'accueil, colonne par colonne. Trois colonnes de quatre ou
    /// cinq affiches, chacune doublée à l'affichage pour boucler sans couture.
    static var wallColumns: [[OnboardingFilm]] {
        [
            [godfather, matrix, parasite, backToTheFuture, interstellar],
            [pulpFiction, dune, titanic, fightClub, lordOfTheRings],
            [lionKing, inception, jurassicPark, forrestGump],
        ]
    }

    /// Les cartes de l'écran des gestes, dans l'ordre où elles passent.
    static var gestureDeck: [OnboardingFilm] {
        [backToTheFuture, titanic, lionKing, forrestGump, fightClub]
    }

    /// Les cinquante affiches de l'écran des goûts, dans l'ordre où elles se
    /// remplissent. Les films du mur reprennent leur affiche embarquée (déjà
    /// au cache, voir `seedPosterCache`) ; les autres viennent de TMDB, en
    /// petite taille : une case fait un dixième de la largeur de l'écran.
    ///
    /// Les chemins ont été relevés sur TMDB le 21 décembre 2026. Une affiche
    /// qui ne viendrait pas laisse sa case vide, comme avant qu'elle se
    /// remplisse : rien ne casse.
    static var tastePosters: [URL] {
        let wall = Dictionary(
            wallColumns.joined().map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return tasteGrid.compactMap { (id: Int, path: String?) -> URL? in
            if let path { return URL(string: "https://image.tmdb.org/t/p/w154\(path)") }
            return wall[id]?.posterURL
        }
    }

    /// L'identifiant TMDB et le chemin de l'affiche ; `nil` pour un film du
    /// mur. Pas une chaîne traduite : une `static let` ne pose ici aucun
    /// problème.
    private static let tasteGrid: [(Int, String?)] = [
        (68718, "/7oWY8VDWW7thTzWh3OKYRkWUlD5.jpg"),
        (489, "/z2FnLKpFi1HPO7BEJxdkv6hpJSU.jpg"),
        (98, "/aDb548BOkFfI4nFm0kx8A3Ezh7H.jpg"),
        (85, "/ceG9VzoRAVGwivFU403Wc3AHRys.jpg"),
        (8587, nil),
        (361743, "/n0YuM4f5lvGAP6MAW2kBIzugXnc.jpg"),
        (27205, nil),
        (77338, "/1QU7HKgsQbGpzsJbJK4pAVQV9F5.jpg"),
        (475557, "/udDclJoHjfjb8Ekgsd4FDteOkCU.jpg"),
        (640, "/ctjEj2xM32OvBXCq8zAdK3ZrsAj.jpg"),
        (10681, "/hbhFnRzzg6ZDmm8YAmxBnQpQIPh.jpg"),
        (207, "/erzbMlcNHOdx24AXOcn2ZKA7R1q.jpg"),
        (11, "/fai0rspsNeJCS69wHNjOdWxcI7P.jpg"),
        (550, nil),
        (238, nil),
        (335984, "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg"),
        (313369, "/uDO8zWDhfWwoFdKS4fzkUJt0Rf0.jpg"),
        (329, nil),
        (807, "/191nKfP0ehp3uIvWqgPbFmI4lv9.jpg"),
        (2062, "/t3vaWRPSf6WjDSamIkKDs1iQWna.jpg"),
        (1124, "/Ag2B2KHKQPukjH7WutmgnnSNurZ.jpg"),
        (419430, "/tFXcEccSQMf3lfhfXKSU9iRBpa3.jpg"),
        (12, "/eHuGQ10FUzK1mdOY69wF5pGgEf5.jpg"),
        (597, nil),
        (769, "/9OkCLM73MIU2CrKZbqiT8Ln1wY2.jpg"),
        (694, "/uAR0AWqhQL1hQa69UDEbb2rE5Wx.jpg"),
        (274, "/uS9m8OBk1A8eM9I042bx8XXpqAq.jpg"),
        (603, nil),
        (76341, "/ulcAi4dKpAjHwYGS08vNyx9H6I9.jpg"),
        (671, "/wuMc08IPKEatf9rnMNXvIDxqP4W.jpg"),
        (637, "/74hLDKjD5aGYOotO6esUVaeISa2.jpg"),
        (862, "/uXDfjJbdP4ijW5hWSBrPrlKpxab.jpg"),
        (14160, "/mFvoEwSfLqbcWwFsDjQebn9bzFe.jpg"),
        (194, "/nSxDa3M9aMvGVLoItzWTepQ5h5d.jpg"),
        (278, "/9cqNxx0GxF0bflZmeSMuL5tnGzr.jpg"),
        (680, nil),
        (496243, nil),
        (13, nil),
        (155, "/qJ2tW6WMUDux911r6m7haRef0WH.jpg"),
        (37165, "/vuza0WqY239yBXOadKlGwJsZJFE.jpg"),
        (18, "/fPtlCO1yQtnoLHOwKtWz7db6RGU.jpg"),
        (120467, "/eWdyYQreja6JGCzqHWXpWHDrrPo.jpg"),
        (438631, nil),
        (424, "/sF1U4EUQS8YHUYjNl3pMGNIQyr0.jpg"),
        (157336, nil),
        (105, nil),
        (286217, "/5BHuvQ6p9kfc091Z8RiFNhCwL4b.jpg"),
        (244786, "/7fn624j5lj3xTme2SgiLCeuedmO.jpg"),
        (120, nil),
        (129, "/jUo8cNmU400WtZiJss45HNXlQ2e.jpg"),
    ]

    /// Pose les affiches embarquées dans le cache des affiches : la carte de
    /// l'écran des gestes, qui lit ce cache, les trouve aussi sans réseau.
    static func seedPosterCache() {
        let films = Set(wallColumns.flatMap { $0 } + gestureDeck)
        for film in films {
            guard let url = film.posterURL, let image = film.bundledPoster else { continue }
            PosterImageCache.shared.seed(image, for: url)
        }
    }
}
