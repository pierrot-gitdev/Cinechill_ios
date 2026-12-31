import Foundation

enum APIEndpoints {
    static func popularMovies(page: Int, genreID: Int? = nil, providerIDs: [Int] = []) -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "page", value: String(page)),
        ]
        if let genreID {
            items.append(URLQueryItem(name: "genreId", value: String(genreID)))
        }
        if !providerIDs.isEmpty {
            items.append(URLQueryItem(name: "providerIds", value: providerIDs.map(String.init).joined(separator: ",")))
            items.append(URLQueryItem(name: "watchRegion", value: WatchRegion.current))
        }
        return buildURL(baseURL: baseURL, functionName: "getpopularmovies", queryItems: items)
    }

    static func movieDetails(id: Int) -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getmoviedetails", queryItems: [
            URLQueryItem(name: "id", value: String(id)),
        ])
    }

    /// Les opus d'une saga, pour la feuille qui propose d'ajouter les autres.
    static func collection(id: Int) -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getcollection", queryItems: [
            URLQueryItem(name: "id", value: String(id)),
        ])
    }

    /// Plusieurs sagas d'un coup, pour ranger la galerie.
    static func collections(ids: [Int]) -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getcollections", queryItems: [
            URLQueryItem(name: "ids", value: ids.map(String.init).joined(separator: ",")),
        ])
    }

    // MARK: - Les artistes

    /// La page d'un acteur ou d'un réalisateur.
    static func artist(id: Int) -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getartist", queryItems: [
            URLQueryItem(name: "id", value: String(id)),
        ])
    }

    static func searchArtists() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "searchartists", queryItems: [])
    }

    static func hallOfFame() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "gethalloffame", queryItems: [])
    }

    static func updateHallOfFame() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "updatehalloffame", queryItems: [])
    }

    /// Les titres qui comptent pour quelques artistes trouvés par la recherche.
    static func artistCounts() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getartistcounts", queryItems: [])
    }

    static func setTopFilms() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "settopfilms", queryItems: [])
    }

    /// Parmi mes films, ceux qu'un ami a vus et ceux que je lui ai recommandés.
    static func friendFilms() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getfriendfilms", queryItems: [])
    }

    // MARK: - Les séries

    static func tvDetails(id: Int) -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "gettvdetails", queryItems: [
            URLQueryItem(name: "id", value: String(id)),
        ])
    }

    static func tvSeason(id: Int, season: Int) -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "gettvseason", queryItems: [
            URLQueryItem(name: "id", value: String(id)),
            URLQueryItem(name: "season", value: String(season)),
        ])
    }

    static func enrichSeasons() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "enrichseasons", queryItems: [])
    }

    static func setNextEpisode() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "setnextepisode", queryItems: [])
    }

    static func movieGenres() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getmoviegenres", queryItems: [])
    }

    /// Les genres et l'affiche qui illustre chacun dans « Parcourir ».
    static func genreCovers() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getmoviegenres", queryItems: [
            URLQueryItem(name: "covers", value: "1"),
        ])
    }

    static func movieProviders() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getmovieproviders", queryItems: [
            URLQueryItem(name: "watchRegion", value: WatchRegion.current),
        ])
    }

    static func setMediaStatus() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "setmediastatus", queryItems: [])
    }

    /// Combien de fois un film de la galerie a été vu.
    static func setViewCount() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "setviewcount", queryItems: [])
    }

    static func setGalleryLove() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "setgallerylove", queryItems: [])
    }

    /// Plusieurs titres d'un geste.
    static func setLibraryEntries() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "setlibraryentries", queryItems: [])
    }

    static func enrichCandidates() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "enrichcandidates", queryItems: [])
    }

    /// L'état des Portes.
    static func doors() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getdoors", queryItems: [])
    }

    static func sessionOutcome() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "recordsessionoutcome", queryItems: [])
    }

    // MARK: - CinéMatch v2

    static func cineMatchStarters() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getcinematchstarters", queryItems: [])
    }

    static func cineMatchPicks() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getcinematchpicks", queryItems: [])
    }

    static func cineMatchDaily() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getcinematchdaily", queryItems: [])
    }

    static func cineMatchExposure() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "recordcinematchexposure", queryItems: [])
    }

    static func swipeFeed() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getswipefeed", queryItems: [])
    }

    static func recordSwipes() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "recordswipes", queryItems: [])
    }

    static func probeGrid() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getprobegrid", queryItems: [])
    }

    static func deckSheet() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getdecksheet", queryItems: [])
    }

    static func homeRows() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "gethomerows", queryItems: [])
    }

    static func evaluateBadges() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "evaluatebadges", queryItems: [])
    }

    static func deleteAccount() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "deleteaccount", queryItems: [])
    }

    /// Une clé de récupération pour le compte ouvert (`SessionRestore`).
    static func issueRestoreKey() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "issuerestorekey", queryItems: [])
    }

    /// Change une clé de récupération en session, sans jeton : le téléphone
    /// n'a encore aucun compte ouvert.
    static func restoreSession() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "restoresession", queryItems: [])
    }

    /// Réunit la galerie du téléphone à un compte Apple ou Google retrouvé.
    static func mergeAccount() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "mergeaccount", queryItems: [])
    }

    // MARK: - Le Hall

    static func claimHandle() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "claimhandle", queryItems: [])
    }

    /// Contrôle de disponibilité, sans réservation — appelé pendant la saisie,
    /// avant que le compte n'existe et donc avant qu'un jeton Firebase ne
    /// soit disponible. `claimHandle` reste seule à trancher pour de bon.
    static func handleAvailable(handle: String) -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "handleavailable", queryItems: [
            URLQueryItem(name: "handle", value: handle),
        ])
    }

    static func followUser() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "followuser", queryItems: [])
    }

    static func unfollowUser() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "unfollowuser", queryItems: [])
    }

    static func sendSuggestion() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "sendsuggestion", queryItems: [])
    }

    static func respondToSuggestion() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "respondtosuggestion", queryItems: [])
    }

    static func suggestionTargets() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getsuggestiontargets", queryItems: [])
    }

    static func publicProfile() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getpublicprofile", queryItems: [])
    }

    /// Tous les films de la galerie d'un profil, pour l'écran « Sa galerie ».
    static func publicGallery() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getpublicgallery", queryItems: [])
    }

    /// Le nom public, écrit par le serveur avec ses préfixes de recherche :
    /// le client n'a pas le droit d'écrire ces derniers, sans quoi n'importe
    /// qui pourrait apparaître dans la recherche du nom d'un autre.
    static func setPublicName() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "setpublicname", queryItems: [])
    }

    static func followSuggestions() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getfollowsuggestions", queryItems: [])
    }

    static func dismissFollowSuggestion() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "dismissfollowsuggestion", queryItems: [])
    }

    static func searchProfiles() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "searchprofiles", queryItems: [])
    }

    /// Tous les profils, par pages.
    static func listProfiles() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "listprofiles", queryItems: [])
    }

    // MARK: - Blocage et signalement

    static func blockUser() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "blockuser", queryItems: [])
    }

    static func unblockUser() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "unblockuser", queryItems: [])
    }

    static func blockedUsers() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getblockedusers", queryItems: [])
    }

    static func reportUser() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "reportuser", queryItems: [])
    }

    // MARK: - La recherche

    static func searchTitles() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "searchtitles", queryItems: [])
    }

    /// Films ou séries filtrés par date, genre et pays.
    static func browseTitles() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "browsetitles", queryItems: [])
    }

    // MARK: - Les chiffres de l'app

    /// Une visite. Voir `VisitReporter`.
    static func recordVisit() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "recordvisit", queryItems: [])
    }

    // MARK: - Les notifications

    /// Rattache le jeton FCM de l'appareil au compte, avec la langue de l'app
    /// et le fuseau : le serveur rédige et date chaque notification avec.
    static func registerDevice() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "registerdevice", queryItems: [])
    }

    /// Détache le jeton. Appelé à la déconnexion, avec le compte qui s'en va.
    static func unregisterDevice() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "unregisterdevice", queryItems: [])
    }

    /// La réponse à « Tu as regardé ce film hier ? ».
    static func setFilmVerdict() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "setfilmverdict", queryItems: [])
    }

    /// Publie ou retire la photo de profil.
    static func setAvatar() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "setavatar", queryItems: [])
    }

    /// Une page de planche de goût : « adorés » ou « pas aimés ».
    static func tasteGrid() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "gettastegrid", queryItems: [])
    }

    static func recordDeceptionGrid() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "recorddeceptiongrid", queryItems: [])
    }

    static func axisQuestion() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "getaxisquestion", queryItems: [])
    }

    static func axisAnswer() -> URL? {
        guard let baseURL = BackendConfiguration.baseURL else { return nil }
        return buildURL(baseURL: baseURL, functionName: "recordaxisanswer", queryItems: [])
    }

    /// Les fonctions qui chargent la carte des films : elles ont leur service,
    /// `cinematch`, à la mémoire taillée pour elle.
    ///
    /// Toutes les autres passent par `api`, sous leur nom. Chaque service du
    /// backend s'éteint quand personne ne l'appelle, et met deux à trois
    /// secondes à se rallumer : réunies, les fonctions se gardent éveillées,
    /// et l'écran de départ de CinéMatch réveille celui qui calcule les cinq.
    /// Un nom absent de `API_ROUTES` ou de `CINEMATCH_ROUTES`, côté backend,
    /// répond 404 : y ajouter la fonction et déployer d'abord.
    private static let cineMatchRoutes: Set<String> = [
        "getcinematchstarters", "getcinematchpicks", "getcinematchdaily",
        "getaxisquestion", "gettastegrid",
    ]

    private static func buildURL(baseURL: URL, functionName: String, queryItems: [URLQueryItem]) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }

        if let host = components.host, let dashIndex = host.firstIndex(of: "-") {
            let service = cineMatchRoutes.contains(functionName) ? "cinematch" : "api"
            components.host = service + host[dashIndex...]
        }

        components.path = "/\(functionName)"
        components.queryItems = queryItems
        return components.url
    }
}

