//
//  TitleBrowser.swift
//  Cinechill_iOS
//

import Foundation

/// Les titres qui passent les filtres, chargés page après page.
///
/// Les derniers résultats restent affichés jusqu'aux suivants, comme pour la
/// recherche par titre : effacés à chaque choix dans la feuille, ils
/// clignoteraient derrière elle.
@Observable
@MainActor
final class TitleBrowser {
    /// Ce qu'on demande. Deux demandes égales rendent la même liste.
    struct Request: Hashable {
        let type: MediaType
        let query: String
        let filters: TitleFilters
    }

    private static let debounce: Duration = .milliseconds(250)

    private(set) var items: [MediaItem] = []
    /// `nil` tant que la demande en cours n'a pas répondu : un compte d'avant
    /// serait faux.
    private(set) var total: Int?
    private(set) var relaxed: [RelaxedFilter] = []
    private(set) var hasMore = false
    private(set) var isLoading = false
    /// L'échec de la première page, puis celui de la suite.
    private(set) var errorMessage: String?
    private(set) var moreFailed = false
    /// La dernière page reçue : la fin de liste s'en sert pour redemander.
    private(set) var page = 0
    /// Change à chaque nouvelle liste, pour repartir du haut.
    private(set) var generation = 0

    private let client: any TitleSearching
    private var request: Request?
    private var task: Task<Void, Never>?
    private var isLoadingMore = false

    init(client: any TitleSearching) {
        self.client = client
    }

    /// Charge la première page d'une demande, ou l'oublie si elle est vide.
    func load(_ newRequest: Request?, force: Bool = false) {
        guard newRequest != request || force else { return }
        task?.cancel()
        isLoadingMore = false
        // Des films ne doivent pas passer pour des séries le temps d'un appel.
        if newRequest?.type != request?.type { items = [] }
        request = newRequest
        total = nil
        errorMessage = nil
        moreFailed = false

        guard let newRequest else {
            items = []
            relaxed = []
            hasMore = false
            isLoading = false
            return
        }

        isLoading = true
        task = Task { [weak self, client] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            do {
                let result = try await Self.fetch(newRequest, page: 1, client: client)
                guard !Task.isCancelled, let self else { return }
                self.items = result.items
                self.total = result.total
                self.relaxed = result.relaxed
                self.hasMore = result.hasMore
                self.page = 1
                self.generation += 1
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.items = []
                self.hasMore = false
            }
            self?.isLoading = false
        }
    }

    func reload() {
        load(request, force: true)
    }

    /// La page suivante. Sans effet pendant un chargement.
    func loadMore() {
        guard hasMore, !isLoading, !isLoadingMore, let request else { return }
        isLoadingMore = true
        moreFailed = false
        let next = page + 1
        task = Task { [weak self, client] in
            do {
                let result = try await Self.fetch(request, page: next, client: client)
                guard !Task.isCancelled, let self else { return }
                // Deux films à égalité de votes peuvent changer de page entre
                // deux appels : la même affiche ne doit pas revenir.
                let known = Set(self.items.map(\.id))
                self.items += result.items.filter { !known.contains($0.id) }
                self.hasMore = result.hasMore
                self.page = next
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.moreFailed = true
            }
            self?.isLoadingMore = false
        }
    }

    private static func fetch(
        _ request: Request, page: Int, client: any TitleSearching
    ) async throws -> TitleBrowsePage {
        #if DEBUG
        if let fixture = DebugFixtures.browse(request.type, filters: request.filters, page: page) { return fixture }
        #endif
        return try await client.browse(
            request.type,
            query: request.query.isEmpty ? nil : request.query,
            filters: request.filters,
            page: page
        )
    }
}

/// Tous les profils, chargés vingt par vingt.
@Observable
@MainActor
final class ProfileDirectory {
    private(set) var profiles: [PublicProfile] = []
    /// Vrai dès la première réponse, même vide.
    private(set) var hasLoaded = false
    private(set) var errorMessage: String?
    private(set) var moreFailed = false
    private(set) var hasMore = true
    private(set) var page = 0

    private var cursor: ProfileCursor?
    private var isLoading = false

    /// La première page, une seule fois par ouverture de la recherche.
    func loadIfNeeded(store: SocialStore) async {
        guard !hasLoaded else { return }
        await loadMore(store: store)
    }

    /// L'appel vit dans sa propre tâche : celle de la vue est annulée dès que la
    /// fin de liste sort de l'écran ou qu'on change d'onglet, et la page
    /// demandée serait perdue.
    func loadMore(store: SocialStore) async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        moreFailed = false
        await Task { await fetchNext(store: store) }.value
    }

    private func fetchNext(store: SocialStore) async {
        defer { isLoading = false }
        do {
            let result = try await store.profiles(after: cursor)
            // Un profil qui vient de ranger un film change de rang, et peut
            // revenir dans la page suivante.
            let known = Set(profiles.map(\.id))
            profiles += result.profiles.filter { !known.contains($0.id) }
            cursor = result.next
            hasMore = result.next != nil
            page += 1
            hasLoaded = true
        } catch {
            if hasLoaded {
                moreFailed = true
            } else {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
