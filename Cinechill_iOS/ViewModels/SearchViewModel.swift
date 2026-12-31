//
//  SearchViewModel.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth
import SwiftUI

/// Ce qu'on cherche : un film, une série, un acteur ou un réalisateur, ou
/// quelqu'un qui utilise l'app.
///
/// Pas de portée « Tout » : chaque liste reste homogène, et le passage de l'une
/// à l'autre est immédiat puisque les deux sources répondent à chaque frappe.
enum SearchScope: Hashable, CaseIterable {
    case films
    case series
    case artists
    case profiles

    var title: String {
        switch self {
        case .films: String(localized: "Films", bundle: .app)
        case .series: String(localized: "Séries", bundle: .app)
        case .artists: String(localized: "Artistes", bundle: .app)
        case .profiles: String(localized: "Profils", bundle: .app)
        }
    }

    /// Ce que le champ propose de taper : il suit l'onglet.
    var placeholder: String {
        switch self {
        case .films: String(localized: "Chercher un film", bundle: .app)
        case .series: String(localized: "Chercher une série", bundle: .app)
        case .artists: String(localized: "Chercher un artiste", bundle: .app)
        case .profiles: String(localized: "Chercher un profil", bundle: .app)
        }
    }

    /// Le format cherché, ou rien pour les personnes.
    var mediaType: MediaType? {
        switch self {
        case .films: .movie
        case .series: .tv
        case .artists, .profiles: nil
        }
    }
}

/// Où l'on en est des pages d'une recherche.
struct TitlePaging {
    /// Ce qui a été cherché : la frappe a pu continuer depuis.
    var needle = ""
    var more: Set<MediaType> = []
    var failed: Set<MediaType> = []
    private var pages: [MediaType: Int] = [:]

    func page(of type: MediaType) -> Int { pages[type] ?? 1 }

    mutating func advance(_ type: MediaType, hasMore: Bool) {
        pages[type] = page(of: type) + 1
        if !hasMore { more.remove(type) }
    }
}

/// La recherche de l'app : films, séries, artistes et profils.
///
/// La rapidité vient de la frappe, pas d'un bouton : chaque caractère relance
/// la recherche, amortie de 250 ms pour qu'une saisie continue n'en déclenche
/// qu'une. Les deux sources partent ensemble (le serveur pour les titres,
/// Firestore pour les profils) et échouent chacune de son côté : un TMDB
/// injoignable n'empêche pas de trouver quelqu'un.
@Observable
@MainActor
final class SearchViewModel {
    private static let debounce: Duration = .milliseconds(250)
    /// Ce qu'on attend avant de quitter une liste qui a des résultats : en
    /// pleine frappe, l'onglet changerait sous les yeux pour un mot pas fini.
    private static let switchPause: Duration = .milliseconds(350)

    var query: String = ""
    private(set) var scope: SearchScope
    /// L'onglet choisi par la personne, d'où l'on juge si le titre tapé vise
    /// l'autre format. Distinct de `scope`, que la recherche peut déplacer : si
    /// la suite de la frappe dément la bascule, on revient ici.
    private var chosenScope: SearchScope
    /// Un onglet touché pendant une recherche est une réponse : on ne la
    /// contredit plus avant que le champ soit vidé.
    private var isScopeLocked = false
    /// Ce qu'on sait du titre cherché. Gardé d'une portée à l'autre.
    private(set) var filters = TitleFilters()

    /// Les titres filtrés, et la liste de tous les profils.
    let browser: TitleBrowser
    let directory = ProfileDirectory()

    private(set) var titles: [MediaItem] = []
    /// La suite des titres trouvés, format par format.
    private(set) var titlePaging = TitlePaging()
    private(set) var artists: [ArtistResult] = []
    private(set) var profiles: [PublicProfile] = []
    /// La requête à laquelle les résultats correspondent, citée mot pour mot
    /// dans l'état vide.
    private(set) var settledQuery: String = ""
    /// Les sources qui n'ont pas encore répondu à la requête en cours.
    private var pending: Set<Source> = []
    var isSearching: Bool { !pending.isEmpty }
    /// Les échecs restent affichés jusqu'à la réponse suivante, et les derniers
    /// résultats avec eux : effacés à chaque touche, ils clignoteraient.
    private(set) var titlesError: String?
    private(set) var artistsError: String?
    private(set) var profilesError: String?
    private(set) var recents: [SearchRecent] = []

    private let titleClient: any TitleSearching
    private let recentsStore: SearchRecentsStore
    private var searchTask: Task<Void, Never>?

    /// Les récents appartiennent au compte connecté : sur un appareil partagé,
    /// l'un ne voit pas ce que l'autre a ouvert.
    init(scope: SearchScope, titleClient: any TitleSearching = BackendTitleSearchClient()) {
        self.scope = scope
        self.chosenScope = scope
        self.titleClient = titleClient
        self.browser = TitleBrowser(client: titleClient)
        self.recentsStore = SearchRecentsStore(uid: Auth.auth().currentUser?.uid)
        self.recents = recentsStore.load()
    }

    // MARK: - La saisie

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Un `@` en tête cherche un pseudo, et seulement un pseudo.
    var isProfileQuery: Bool { trimmedQuery.hasPrefix("@") }

    private var needle: String {
        guard isProfileQuery else { return trimmedQuery }
        return String(trimmedQuery.dropFirst()).trimmingCharacters(in: .whitespaces)
    }

    /// Deux caractères pour un titre : en dessous, TMDB rend n'importe quoi.
    /// Après un `@`, un seul suffit : les pseudos sont courts, et la base des
    /// profils l'est aussi.
    var isQueryTooShort: Bool {
        needle.count < (isProfileQuery ? 1 : 2)
    }

    // MARK: - L'onglet

    /// L'onglet touché par la personne.
    func choose(_ scope: SearchScope) {
        self.scope = scope
        chosenScope = scope
        isScopeLocked = !isQueryTooShort
    }

    /// Un `@` en tête ne cherche que des pseudos : l'onglet suit.
    func followProfileQuery() {
        guard isProfileQuery, scope != .profiles else { return }
        scope = .profiles
        chosenScope = .profiles
    }

    /// L'onglet que ces titres désignent : l'autre format s'il domine
    /// nettement, celui qui a été choisi sinon. Jamais avec des filtres : ils
    /// ne valent que pour le format affiché.
    private func guessedScope(for items: [MediaItem], query: String) -> SearchScope {
        guard !isScopeLocked, filters.isEmpty, chosenScope != .profiles else { return scope }
        if chosenScope == .artists {
            // Personne de ce nom, mais un titre connu : c'est lui qu'on cherche.
            guard artists.isEmpty, artistsError == nil, let best = items.max(by: { ($0.voteCount ?? 0) < ($1.voteCount ?? 0) }),
                  (best.voteCount ?? 0) >= 500 else { return .artists }
            return best.mediaType == .movie ? .films : .series
        }
        if SearchScopeGuess.isArtist(artists, titles: items, query: query) { return .artists }
        let films = items.filter { $0.mediaType == .movie }
        let series = items.filter { $0.mediaType == .tv }
        let prefersOther = chosenScope == .films
            ? SearchScopeGuess.prefers(series, over: films, query: query)
            : SearchScopeGuess.prefers(films, over: series, query: query)
        guard prefersOther else { return chosenScope }
        return chosenScope == .films ? .series : .films
    }

    /// Déplace l'onglet, et le dit à VoiceOver : la puce qui s'allume ne
    /// s'entend pas.
    private func move(to scope: SearchScope) {
        guard self.scope != scope else { return }
        self.scope = scope
        AccessibilityNotification.Announcement(scope.title).post()
    }

    // MARK: - Les filtres

    /// Les filtres commandent la liste : films ou séries, avec un filtre au
    /// moins. Les profils n'en ont pas.
    var isBrowsing: Bool { scope.mediaType != nil && !filters.isEmpty }

    /// Change les filtres et relance la liste.
    func updateFilters(_ change: (inout TitleFilters) -> Void) {
        change(&filters)
        refreshBrowser()
    }

    /// À appeler quand la requête ou la portée change. Un genre que le format
    /// n'a pas s'en va : il donnerait une liste vide sans qu'on voie pourquoi.
    func refreshBrowser() {
        guard let type = scope.mediaType else { return }
        filters.keepGenres(of: type)
        guard !filters.isEmpty else {
            browser.load(nil)
            return
        }
        browser.load(.init(type: type, query: isQueryTooShort ? "" : needle, filters: filters))
    }

    // MARK: - Les résultats

    var films: [MediaItem] { titles.filter { $0.mediaType == .movie } }
    var series: [MediaItem] { titles.filter { $0.mediaType == .tv } }

    func count(for scope: SearchScope) -> Int {
        switch scope {
        case .films: films.count
        case .series: series.count
        case .artists: artists.count
        case .profiles: profiles.count
        }
    }

    var currentError: String? {
        switch scope {
        case .films, .series: titlesError
        case .artists: artistsError
        case .profiles: profilesError
        }
    }

    /// Les résultats correspondent-ils bien à ce qui est tapé ? Pendant la
    /// frappe, l'écran ne doit pas annoncer « aucun résultat ».
    ///
    /// Chaque onglet n'attend que ses sources. Films, séries et artistes
    /// attendent les titres et les artistes ensemble : l'onglet se devine
    /// d'après les deux, et « Aucun résultat » ne doit pas passer avant la
    /// bascule.
    var isSettled: Bool {
        let needed: Set<Source> = scope == .profiles ? [.profiles] : [.titles, .artists]
        return pending.isDisjoint(with: needed) && settledQuery == trimmedQuery
    }

    var showsNoResults: Bool {
        isSettled && !isQueryTooShort && count(for: scope) == 0 && currentError == nil
    }

    /// Une autre portée qui a trouvé quelque chose, pour l'offrir quand celle-ci
    /// est vide : on tape « léa » sur Films, et Léa est dans Profils.
    var alternativeScope: SearchScope? {
        SearchScope.allCases.first { $0 != scope && count(for: $0) > 0 }
    }

    // MARK: - Les récents

    func recents(for scope: SearchScope) -> [SearchRecent] {
        let filtered = recents.filter { recent in
            switch (recent, scope) {
            case (.title(let title), .films): title.mediaType == MediaType.movie.rawValue
            case (.title(let title), .series): title.mediaType == MediaType.tv.rawValue
            case (.artist, .artists): true
            case (.profile, .profiles): true
            default: false
            }
        }
        return Array(filtered.prefix(8))
    }

    func recordOpened(_ item: MediaItem) {
        recents = recentsStore.record(.title(.init(item)))
    }

    func recordOpened(_ artist: HallArtist) {
        recents = recentsStore.record(.artist(.init(artist)))
    }

    func recordOpened(_ profile: PublicProfile) {
        recents = recentsStore.record(.profile(.init(profile)))
    }

    func clearRecents() {
        recentsStore.clear()
        recents = []
    }

    // MARK: - La recherche

    func search(store: SocialStore) {
        searchTask?.cancel()
        let typed = trimmedQuery
        let needle = needle
        let profilesOnly = isProfileQuery

        guard !isQueryTooShort else {
            titles = []
            titlePaging = TitlePaging()
            artists = []
            profiles = []
            settledQuery = typed
            titlesError = nil
            artistsError = nil
            profilesError = nil
            pending = []
            // Champ vidé : on reste où l'on est, et la recherche suivante
            // repart de là.
            chosenScope = scope
            isScopeLocked = false
            return
        }

        pending = [.titles, .artists, .profiles]
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled, let self else { return }

            // Chaque source s'affiche dès qu'elle répond : les profils ne
            // retiennent plus les films, ni les films les profils.
            async let profilesShown: Void = self.loadProfiles(needle, typed: typed, store: store)
            async let artistsShown: Void = self.loadArtists(needle, skip: profilesOnly)
            let titleOutcome = await self.loadTitles(needle, skip: profilesOnly)
            await artistsShown

            if !Task.isCancelled {
                // Rien sur l'onglet affiché : la bascule part avec les
                // résultats, sans passer par « Aucun résultat ».
                if case .success(let items) = titleOutcome, self.count(for: self.scope) == 0 {
                    self.move(to: self.guessedScope(for: items, query: needle))
                }
                self.settledQuery = typed
                self.pending.subtract([.titles, .artists])
                if case .success(let items) = titleOutcome {
                    await self.followTitles(items, needle: needle)
                }
            }
            // Attendue jusqu'au bout : un `async let` laissé en route serait annulé.
            await profilesShown
        }
    }

    /// Les sources d'une recherche.
    private enum Source {
        case titles, artists, profiles
    }

    /// Montre les titres trouvés. L'issue revient à l'appelant : l'onglet se
    /// devine d'après elle, une fois les artistes arrivés.
    private func loadTitles(_ needle: String, skip: Bool) async -> Outcome<[MediaItem]> {
        let outcome = await Self.fetchTitles(needle, skip: skip, client: titleClient)
        guard !Task.isCancelled else { return .failure("") }
        switch outcome {
        case .success(let page):
            titles = page.items
            titlePaging = TitlePaging(needle: needle, more: page.more)
            titlesError = nil
            return .success(page.items)
        case .failure(let message):
            titlesError = message
            return .failure(message)
        }
    }

    /// La suite d'un format, demandée par le bout de sa liste. TMDB déplace des
    /// titres d'une page à l'autre : un titre déjà là ne revient pas.
    func loadMoreTitles(_ type: MediaType) async {
        guard titlePaging.more.contains(type) else { return }
        let needle = titlePaging.needle
        titlePaging.failed.remove(type)
        do {
            let page = try await titleClient.searchTitles(
                needle, page: titlePaging.page(of: type) + 1, type: type
            )
            guard !Task.isCancelled, titlePaging.needle == needle else { return }
            let known = Set(titles.map(\.id))
            titles += page.items.filter { !known.contains($0.id) }
            titlePaging.advance(type, hasMore: page.more.contains(type))
        } catch {
            guard !Task.isCancelled, !(error is CancellationError), titlePaging.needle == needle else { return }
            titlePaging.failed.insert(type)
        }
    }

    private func loadArtists(_ needle: String, skip: Bool) async {
        let outcome = await Self.fetchArtists(needle, skip: skip)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .success(let found):
            artists = found
            artistsError = nil
        case .failure(let message):
            artistsError = message
        }
    }

    private func loadProfiles(_ needle: String, typed: String, store: SocialStore) async {
        let outcome = await Self.fetchProfiles(needle, store: store)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .success(let found):
            profiles = found
            profilesError = nil
        case .failure(let message):
            profilesError = message
        }
        settledQuery = typed
        pending.remove(.profiles)
    }

    /// L'autre format domine : l'onglet y passe après une courte pause.
    private func followTitles(_ items: [MediaItem], needle: String) async {
        guard guessedScope(for: items, query: needle) != scope else { return }
        try? await Task.sleep(for: Self.switchPause)
        guard !Task.isCancelled else { return }
        // Relu après la pause : un onglet a pu être touché, un filtre posé.
        move(to: guessedScope(for: items, query: needle))
    }

    /// L'issue d'une source : la liste, ou le message à afficher.
    private enum Outcome<Value: Sendable>: Sendable {
        case success(Value)
        case failure(String)
    }

    private static func fetchTitles(
        _ needle: String, skip: Bool, client: any TitleSearching
    ) async -> Outcome<TitleSearchPage> {
        guard !skip else { return .success(TitleSearchPage(items: [], more: [])) }
        #if DEBUG
        if let fixture = DebugFixtures.titles(matching: needle) {
            return .success(TitleSearchPage(items: fixture, more: []))
        }
        #endif
        do {
            return .success(try await client.searchTitles(needle, page: 1, type: nil))
        } catch {
            return .failure(message(for: error))
        }
    }

    private static func fetchArtists(_ needle: String, skip: Bool) async -> Outcome<[ArtistResult]> {
        guard !skip else { return .success([]) }
        #if DEBUG
        if let fixture = DebugFixtures.artists(matching: needle) { return .success(fixture) }
        #endif
        do {
            return .success(try await ArtistClient().search(needle))
        } catch {
            return .failure(message(for: error))
        }
    }

    /// Retire des résultats les profils bloqués depuis leur affichage.
    func removeProfiles(in uids: Set<String>) {
        guard profiles.contains(where: { uids.contains($0.id) }) else { return }
        profiles.removeAll { uids.contains($0.id) }
    }

    private static func fetchProfiles(_ needle: String, store: SocialStore) async -> Outcome<[PublicProfile]> {
        #if DEBUG
        if let fixture = DebugFixtures.profiles(matching: needle) { return .success(fixture) }
        #endif
        do {
            return .success(try await store.searchProfiles(matching: needle))
        } catch {
            return .failure(message(for: error))
        }
    }

    private nonisolated static func message(for error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
