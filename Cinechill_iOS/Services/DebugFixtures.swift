//
//  DebugFixtures.swift
//  Cinechill_iOS
//

#if DEBUG
import Foundation

/// Des données de test pour la recherche, les artistes, les profils à suivre et le départ
/// de CinéMatch, en Debug seulement.
///
/// Pas d'interrupteur à l'écran : on le pose dans le schéma Xcode, en argument
/// de lancement, `-debugData worst` ou `-debugData empty`. iOS range les
/// arguments de lancement dans `UserDefaults`, d'où la lecture ci-dessous. Sans
/// argument, tout passe par le serveur.
///
/// Le pire cas tient ce qu'on voit en vrai : un nom de trente caractères, un
/// pseudo au maximum de vingt, un profil sans nom, 0 et 1 pour les pluriels,
/// des diacritiques vietnamiens, un titre de film de quatre-vingts caractères,
/// une affiche et une année absentes.
nonisolated enum DebugFixtures {
    enum Mode: String {
        case worst
        case empty
    }

    static var mode: Mode? {
        UserDefaults.standard.string(forKey: "debugData").flatMap(Mode.init(rawValue:))
    }

    /// Pire cas : plus de 200 jours et des durées manquantes.
    static var watchTime: WatchTime? {
        switch mode {
        case nil: nil
        case .empty: WatchTime()
        case .worst: WatchTime(movieMinutes: 181_440, seriesMinutes: 124_500, unknownCount: 3)
        }
    }

    static var followSuggestions: FollowSuggestionsPage? {
        switch mode {
        case nil: nil
        case .empty: FollowSuggestionsPage(followingCount: 0, suggestions: [])
        case .worst: FollowSuggestionsPage(followingCount: 2, suggestions: worstSuggestions)
        }
    }

    /// Les titres trouvés, filtrés comme le ferait TMDB, en gros.
    static func titles(matching query: String) -> [MediaItem]? {
        switch mode {
        case nil: return nil
        case .empty: return []
        case .worst:
            let needle = SocialStore.normalize(query)
            return worstTitles.filter { SocialStore.normalize($0.title).contains(needle) }
        }
    }

    static func profiles(matching query: String) -> [PublicProfile]? {
        switch mode {
        case nil: return nil
        case .empty: return []
        case .worst:
            let words = SocialStore.searchWords(SocialStore.normalize(query))
            return worstSuggestions.map(\.profile).filter { profile in
                let haystack = SocialStore.searchWords(SocialStore.normalize(profile.displayName + " " + profile.handle))
                return words.allSatisfy { word in haystack.contains { $0.hasPrefix(word) } }
            }
        }
    }

    /// La recherche filtrée. Le pire cas : un total à cinq chiffres, des
    /// titres très longs ou d'une lettre, sans année ni affiche, trois pages,
    /// et le western de Corée qui ne rend rien mais s'élargit. Le vide : rien,
    /// et aucun filtre à retirer.
    static func browse(_ type: MediaType, filters: TitleFilters, page: Int) -> TitleBrowsePage? {
        switch mode {
        case nil:
            return nil
        case .empty:
            return TitleBrowsePage(items: [], total: 0, hasMore: false)
        case .worst:
            if filters.genres.contains(.western) {
                return TitleBrowsePage(items: [], total: 0, hasMore: false, relaxed: [
                    RelaxedFilter(kind: .genre, total: 12_430), RelaxedFilter(kind: .country, total: 1),
                ])
            }
            let items = worstStarters.enumerated().map { index, film in
                title(film.id + page * 10_000_000, film.title, type,
                      year: index == 2 ? nil : String(1950 + index * 5), poster: film.posterPath)
            }
            return TitleBrowsePage(items: items, total: 12_430, hasMore: page < 3)
        }
    }

    /// Tous les profils : cinquante, dont les pires noms. Le vide : personne.
    static func profilePage(after cursor: ProfileCursor?) -> ProfilePage? {
        switch mode {
        case nil:
            return nil
        case .empty:
            return ProfilePage(profiles: [], next: nil)
        case .worst:
            let start = cursor?.count ?? 0
            let names = worstSuggestions.map(\.profile)
            let profiles = (start ..< min(start + 20, 50)).map { index in
                let source = names[index % names.count]
                return profile("debug-all-\(index)", source.handle, source.displayName, seen: 50 - index - 1)
            }
            return ProfilePage(
                profiles: profiles,
                next: start + 20 < 50 ? ProfileCursor(count: start + 20, uid: "debug") : nil
            )
        }
    }

    /// Les styles de CinéMatch. Le pire cas mêle un style à un seul film, un
    /// style à deux (une case reste vide), des affiches absentes, et quatre
    /// styles sans aucun film de la galerie sous « Un autre style ». Le vide
    /// rend les dix styles sans un film : une galerie qui n'a rien de classé.
    static func cineMatchStyles(format: MediaFormat) -> [CineMatchStyleTile]? {
        switch mode {
        case nil:
            return nil
        case .empty:
            return CineMatchStyle.allCases.map { CineMatchStyleTile(style: $0, count: 0, films: []) }
        case .worst:
            return [
                CineMatchStyleTile(style: .thriller, count: 48, films: Array(worstStarters.prefix(3))),
                CineMatchStyleTile(style: .scifi, count: 2, films: [worstStarters[6], worstStarters[7]]),
                CineMatchStyleTile(style: .drama, count: 31, films: [worstStarters[3], worstStarters[8], worstStarters[9]]),
                CineMatchStyleTile(style: .animation, count: 7, films: [worstStarters[10], worstStarters[11], worstStarters[2]]),
                CineMatchStyleTile(style: .history, count: 3, films: [worstStarters[12], worstStarters[2], worstStarters[13]]),
                CineMatchStyleTile(style: .comedy, count: 1, films: [worstStarters[9]]),
                CineMatchStyleTile(style: .action, count: 0, films: []),
                CineMatchStyleTile(style: .romance, count: 0, films: []),
                CineMatchStyleTile(style: .horror, count: 0, films: []),
                CineMatchStyleTile(style: .documentary, count: 0, films: []),
            ]
        }
    }

    /// Les films de départ d'un style. Le pire cas : un titre de
    /// quatre-vingts caractères, un titre d'un mot, une affiche absente, une
    /// seconde page de quatre films seulement, et un style d'un seul film
    /// (« Pas ceux-là » n'a alors rien à montrer). Le vide : aucun film.
    static func cineMatchStarters(style: CineMatchStyle, page: Int, format: MediaFormat) -> CineMatchStarterPage? {
        switch mode {
        case nil:
            return nil
        case .empty:
            return CineMatchStarterPage(style: style, page: 0, films: [], hasMore: false)
        case .worst:
            if style == .comedy {
                return CineMatchStarterPage(style: style, page: 0, films: [worstStarters[9]], hasMore: false)
            }
            let current = page % 2
            let films = current == 0 ? Array(worstStarters.prefix(6)) : Array(worstStarters[6 ..< 10])
            return CineMatchStarterPage(style: style, page: current, films: films, hasMore: true)
        }
    }

    /// Les voisins du film choisi. Le pire cas : six facettes, dont les plus
    /// longues que le serveur écrit et une de deux mots,
    /// six films aux titres longs ou absents d'affiche, et les quatre
    /// retouches. Le vide : ni facette, ni voisin, ni retouche, les écrans sont
    /// passés.
    static func cineMatchNear(anchorID: Int, format: MediaFormat) -> CineMatchNearPage? {
        switch mode {
        case nil:
            return nil
        case .empty:
            return CineMatchNearPage(anchorID: anchorID, films: [], tweaks: [])
        case .worst:
            return CineMatchNearPage(
                anchorID: anchorID,
                films: Array(worstStarters.filter { $0.id != anchorID }.suffix(6)),
                facets: [
                    CineMatchFacet(key: "lieu|petite ville",
                                   label: "Une petite ville où tout le monde se connaît"),
                    CineMatchFacet(key: "ambiance|gore", label: "Du gore"),
                    CineMatchFacet(key: "personnages|parent de substitution",
                                   label: "Un adulte qui élève l'enfant d'un autre"),
                    CineMatchFacet(key: "personnages|duo comique", label: "Un duo comique"),
                    CineMatchFacet(key: "situation|imposture",
                                   label: "Quelqu'un qui se fait passer pour un autre"),
                    CineMatchFacet(key: "theme|différence et rejet",
                                   label: "La différence et le regard des autres"),
                ],
                tweaks: CineMatchTweak.allCases
            )
        }
    }

    /// « Lequel est le plus sombre ? ». Le pire cas : un titre de
    /// quatre-vingts caractères avec son affiche face à un titre d'une
    /// lettre sans affiche. Le vide : pas de question, la fiche reste nue.
    static var darkerQuestion: CineMatchDarkerQuestion? {
        switch mode {
        case nil, .empty:
            return nil
        case .worst:
            return CineMatchDarkerQuestion(first: worstStarters[0], second: worstStarters[7])
        }
    }

    /// La watchlist. Le pire cas : un titre de quatre-vingts caractères, un
    /// recommandeur au nom interminable, toutes les échéances (passée,
    /// aujourd'hui, 1, 9, 14, 15, 43 et 90 jours), une entrée sans échéance,
    /// une saison commencée, une saison dont l'épisode n'est pas sorti, un
    /// film pas encore sorti. Les
    /// identifiants sont de vrais films, pour que les durées et les plateformes
    /// arrivent du serveur. Les écritures sur ces entrées restent sur
    /// l'appareil (voir `LibraryStore`). Le vide : rien en attente.
    @MainActor
    static func watchlist(now: Date = .now) -> [WatchlistEntry]? {
        switch mode {
        case nil: return nil
        case .empty: return []
        case .worst: break
        }

        func entry(
            _ film: Int, added: Int, left: Int?, by names: [String] = [], tiktok: String? = nil,
            season: SeasonFacts? = nil, next: Int? = nil, title: String? = nil, release: String? = nil
        ) -> WatchlistEntry {
            let source = worstStarters[film]
            let addedAt = now.addingTimeInterval(-Double(added) * 86400)
            return WatchlistEntry(
                id: season.map { "tv-\(source.id)-s\($0.season)" } ?? "movie-\(source.id)",
                tmdbId: source.id,
                mediaType: season == nil ? .movie : .tv,
                title: title ?? source.title,
                posterPath: source.posterPath,
                overview: nil,
                voteAverage: 7.9,
                genreIds: source.genreIDs,
                releaseDate: release,
                addedAt: addedAt,
                recommendedBy: names.enumerated().map {
                    Recommender(uid: "debug-\($0.offset)", displayName: $0.element, avatarURL: nil, at: addedAt)
                },
                seasonFacts: season,
                nextEpisode: next,
                socialSources: tiktok.flatMap { author in
                    URL(string: "https://www.tiktok.com").map {
                        [SocialSource(platform: .tiktok, url: $0, author: author, at: addedAt)]
                    }
                } ?? [],
                expiresAt: left.map { now.addingTimeInterval(Double($0) * 86400) }
            )
        }

        return [
            entry(0, added: 81, left: 9, by: ["Jean-Baptiste de La Rochefoucauld-Montmorency", "Léa"]),
            entry(1, added: 89, left: 1),
            entry(2, added: 91, left: -1),
            entry(3, added: 90, left: 0),
            entry(5, added: 76, left: 14, tiktok: "cinephile.nocturne.du.dimanche"),
            entry(4, added: 75, left: 15, by: ["Léa"]),
            entry(6, added: 47, left: 43),
            entry(8, added: 0, left: 90),
            entry(9, added: 140, left: nil),
            entry(10, added: 20, left: 12, season: SeasonFacts(season: 12, episodes: 24, episodeRuntime: 52, airedEpisodes: 24),
                  next: 17, title: "Les Aventures extraordinaires d'Adèle Blanc-Sec"),
            entry(11, added: 60, left: 3, season: SeasonFacts(season: 2, episodes: 10, airedEpisodes: 4, nextAirDate: "2027-01-14"),
                  next: 5),
            entry(12, added: 5, left: 400, release: "2099-12-25"),
        ]
    }

    // MARK: - Les données

    private static func profile(_ id: String, _ handle: String, _ name: String?, seen: Int) -> PublicProfile {
        PublicProfile(
            id: id,
            handle: handle,
            displayName: PublicProfile.nameOrHandle(name, handle),
            avatarURL: nil,
            badgeSignature: nil,
            followerCount: 0,
            followingCount: 0,
            galleryCount: seen
        )
    }

    private static let worstSuggestions: [FollowSuggestion] = [
        FollowSuggestion(
            profile: profile("debug-1", "cinephile.nocturne_", nil, seen: 0),
            followsYou: true, mutualCount: 0, mutualName: nil, commonCount: 0
        ),
        FollowSuggestion(
            profile: profile("debug-2", "aleksandra.wisniewsk", "Aleksandra Wiśniewska-Kowalczyk", seen: 2847),
            followsYou: false, mutualCount: 15, mutualName: "Marie-Charlotte", commonCount: 0
        ),
        FollowSuggestion(
            profile: profile("debug-3", "phuong.thao", "Nguyễn Thị Phương Thảo", seen: 58),
            followsYou: false, mutualCount: 2, mutualName: "Léa", commonCount: 0
        ),
        FollowSuggestion(
            profile: profile("debug-4", "jbdlr", "Jean-Baptiste de La Rochefoucauld-Montmorency", seen: 312),
            followsYou: false, mutualCount: 0, mutualName: nil, commonCount: 47
        ),
        FollowSuggestion(
            profile: profile("debug-5", "jo", "Jo", seen: 1),
            followsYou: false, mutualCount: 0, mutualName: nil, commonCount: 1
        ),
        FollowSuggestion(
            profile: profile("debug-6", "soren.k", "Søren Lindqvist", seen: 1203),
            followsYou: false, mutualCount: 1, mutualName: "Léa", commonCount: 0
        ),
    ]

    // MARK: - Les artistes

    /// Le hall. Le pire cas : un nom interminable, un mot de quatorze lettres,
    /// personne en photo, une filmographie de 173 films, une autre d'un seul,
    /// et quelqu'un dont rien ne compte.
    static var hall: HallSnapshot? {
        switch mode {
        case nil: nil
        case .empty: HallSnapshot()
        case .worst: HallSnapshot(
            entries: worstArtists.enumerated().map { index, artist in
                HallEntry(
                    artist: artist,
                    titles: (0 ..< [173, 3, 12, 0, 26, 7, 3][index % 7]).map {
                        CountedTitle(mediaType: $0 % 5 == 4 ? .tv : .movie, tmdbId: 900_000 + index * 1000 + $0, seasons: $0 % 5 == 4 ? 4 : 0)
                    },
                    releases: index < 2 ? [
                        ArtistRelease(item: upcoming(index), inTheaters: index == 0, isOut: false),
                    ] : []
                )
            },
            // Comptés sur la vraie galerie : un ou deux de ces films vus, et la
            // personne s'affiche dans « Bientôt ».
            near: worstArtists.prefix(3).enumerated().map { index, artist in
                NearArtist(
                    artist: HallArtist(
                        id: artist.id + 100, name: artist.name, profilePath: nil, role: artist.role, isWoman: artist.isWoman
                    ),
                    titles: ([[27_205, 807], [157_336, 680], [155, 13]][index] + [999_001, 999_002, 999_003]).map {
                        CountedTitle(mediaType: .movie, tmdbId: $0, seasons: 0)
                    }
                )
            }
        )
        }
    }

    /// Dix films aux titres pires cas ; rien dans le vide.
    static var topFilms: [MediaItem]? {
        switch mode {
        case nil: nil
        case .empty: []
        case .worst: worstStarters.prefix(10).map { film in
            title(film.id, film.title, .movie, year: nil, poster: film.posterPath)
        }
        }
    }

    /// Un film sur trois déjà vu, un sur sept déjà recommandé. Le vide : tout
    /// est déjà vu.
    static func friendFilms(among ids: [String]) -> FriendFilms? {
        switch mode {
        case nil: nil
        case .empty: FriendFilms(seen: Set(ids))
        case .worst: FriendFilms(
            seen: Set(ids.enumerated().filter { $0.offset % 3 == 1 }.map(\.element)),
            suggested: Set(ids.enumerated().filter { $0.offset % 7 == 2 }.map(\.element))
        )
        }
    }

    static func artists(matching query: String) -> [ArtistResult]? {
        switch mode {
        case nil: return nil
        case .empty: return []
        case .worst:
            let needle = SocialStore.normalize(query)
            return worstArtists.filter { SocialStore.normalize($0.name).contains(needle) }.map {
                ArtistResult(artist: $0, popularity: 1, knownFor: Array(worstTitles.prefix(3)))
            }
        }
    }

    /// Le vide : quelqu'un dont TMDB ne sait rien.
    static func artistPage(_ person: CastPerson) -> ArtistPage? {
        let artist = worstArtists.first { $0.id == person.id }
            ?? HallArtist(id: person.id, name: person.name, profilePath: person.profilePath, role: .actor, isWoman: true)
        switch mode {
        case nil: return nil
        case .empty: return ArtistPage(artist: artist, credits: [])
        case .worst:
            let role = "Le professeur Maximilian von Hohenstaufen (jeune)"
            let credits = worstTitles.enumerated().map { index, item in
                ArtistCredit(
                    item: item, character: index % 2 == 0 ? role : nil,
                    standing: index == 4 ? .other : .counted,
                    hasFrenchDate: true, inTheaters: true, seasons: item.seasonCount ?? 0
                )
            }
            return ArtistPage(artist: artist, credits: [
                ArtistCredit(item: upcoming(0), character: nil, standing: .upcoming,
                             hasFrenchDate: false, inTheaters: true, seasons: 0),
            ] + credits)
        }
    }

    private static func upcoming(_ index: Int) -> MediaItem {
        MediaItem(
            tmdbId: 999_100 + index, mediaType: .movie,
            title: "Le Très Long Voyage de retour des enfants de la montagne, deuxième partie",
            posterPath: nil, overview: nil, voteAverage: nil, voteCount: nil, genreIds: [],
            releaseDate: index == 0 ? "2027-12-15" : "2028-01-05"
        )
    }

    private static let worstArtists: [HallArtist] = [
        HallArtist(id: 990_001, name: "Marie-Élisabeth de La Rochefoucauld-Montbéliard", profilePath: nil, role: .actor, isWoman: true),
        HallArtist(id: 990_002, name: "Arnold Schwarzenegger", profilePath: nil, role: .actor, isWoman: false),
        HallArtist(id: 990_003, name: "Nguyễn Trãi", profilePath: nil, role: .director, isWoman: false),
        HallArtist(id: 990_004, name: "M", profilePath: nil, role: .director, isWoman: true),
        HallArtist(id: 990_005, name: "Apichatpong Weerasethakul", profilePath: nil, role: .director, isWoman: false),
        HallArtist(id: 990_006, name: "Ari Aster", profilePath: nil, role: .director, isWoman: false),
        HallArtist(id: 990_007, name: "Léa Seydoux", profilePath: nil, role: .actor, isWoman: true),
    ]

    private static func title(
        _ id: Int, _ title: String, _ type: MediaType, year: String?, poster: String?, seasons: Int? = nil
    ) -> MediaItem {
        MediaItem(
            tmdbId: id,
            mediaType: type,
            title: title,
            posterPath: poster,
            overview: nil,
            voteAverage: nil,
            voteCount: nil,
            genreIds: [],
            releaseDate: year.map { "\($0)-01-01" },
            seasonCount: seasons
        )
    }

    private static func starter(_ id: Int, _ title: String, poster: String?, genres: [Int]) -> CineMatchGalleryFilm {
        CineMatchGalleryFilm(id: id, title: title, posterPath: poster, releaseDate: nil, genreIDs: genres)
    }

    private static let worstStarters: [CineMatchGalleryFilm] = [
        starter(935, "Docteur Folamour ou : comment j'ai appris à ne plus m'en faire et à aimer la bombe",
                poster: "/7SixLzxcqezsXDFAlGu1cv6vMAu.jpg", genres: [35, 10752]),
        starter(949, "Heat", poster: "/umSVjVdbVwtx5ryCA2QXL44Durm.jpg", genres: [80, 18, 28]),
        starter(999_002, "Les Aventures extraordinaires d'Adèle Blanc-Sec", poster: nil, genres: [12, 14]),
        starter(146_233, "Prisoners", poster: "/uhviyknTT5cEQXbn6vWIqfM4vGm.jpg", genres: [18, 53, 80]),
        starter(807, "Se7en", poster: "/191nKfP0ehp3uIvWqgPbFmI4lv9.jpg", genres: [80, 9648, 53]),
        starter(11_423, "Memories of Murder", poster: "/jcgUjx1QcupGzjntTVlnQ15lHqy.jpg", genres: [80, 18, 53]),
        starter(157_336, "Interstellar", poster: "/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg", genres: [12, 18, 878]),
        starter(832, "M", poster: nil, genres: [80, 53]),
        starter(64_690, "Drive", poster: "/602vevIURmpDfzbnv5Ubi6wIkQm.jpg", genres: [18, 53, 80]),
        starter(112_198, "Le Prénom", poster: "/5xKkDkv506CiSp99SxmHLsnaoFs.jpg", genres: [35]),
        starter(129, "Le Voyage de Chihiro", poster: "/39wmItIWsg5sZMyRUHLkWBcuVCM.jpg", genres: [16, 10751, 14]),
        starter(999_004, "Ernest et Célestine : le voyage en Charabie", poster: nil, genres: [16, 10751]),
        starter(999_005, "Nguyễn Trãi và Những Ngày Tháng Cuối Cùng Của Đời Ông", poster: nil, genres: [36, 10752]),
        starter(999_006, "1917", poster: nil, genres: [10752, 36]),
    ]

    private static let worstTitles: [MediaItem] = [
        title(935, "Docteur Folamour ou : comment j'ai appris à ne plus m'en faire et à aimer la bombe",
              .movie, year: "1964", poster: "/7SixLzxcqezsXDFAlGu1cv6vMAu.jpg"),
        title(999_001, "Dunes", .movie, year: nil, poster: nil),
        title(27_022, "Les Aventures extraordinaires d'Adèle Blanc-Sec", .movie, year: "2010", poster: nil),
        title(45_016, "Bron/Broen", .tv, year: "2011", poster: nil, seasons: 4),
        title(90_228, "Dune : Prophecy", .tv, year: "2024", poster: nil, seasons: 1),
        title(693_134, "Dune : Deuxième partie", .movie, year: "2024", poster: nil),
    ]
}
#endif
