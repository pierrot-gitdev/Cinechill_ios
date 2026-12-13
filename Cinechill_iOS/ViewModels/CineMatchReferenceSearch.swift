//
//  CineMatchReferenceSearch.swift
//  Cinechill_iOS
//

import Foundation

/// La recherche de « Un film comme… » : des titres, dans un seul format.
///
/// Même source et même rythme que `SearchViewModel` : chaque frappe relance la
/// recherche, amortie de 250 ms, et annule la précédente. Elle n'en reprend ni
/// les profils, ni les portées, ni les récents.
@Observable
@MainActor
final class CineMatchReferenceSearch {
    private static let debounce: Duration = .milliseconds(250)

    var query = ""

    /// Films et séries mêlés, comme le serveur les rend.
    private var titles: [MediaItem] = []
    /// La requête à laquelle `titles` ou l'échec répondent.
    private var settledQuery = ""
    private(set) var isSearching = false
    private(set) var errorMessage: String?

    private let client: any TitleSearching
    private var searchTask: Task<Void, Never>?

    init(client: any TitleSearching) {
        self.client = client
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Sous deux caractères, TMDB rend n'importe quoi : on ne cherche pas.
    var isQueryTooShort: Bool { trimmedQuery.count < 2 }

    func results(for format: MediaFormat) -> [MediaItem] {
        titles.filter { $0.mediaType == format.mediaType }
    }

    /// La recherche est finie et n'a rien trouvé dans ce format. Pendant la
    /// frappe, l'écran ne l'annonce pas.
    func foundNothing(for format: MediaFormat) -> Bool {
        !isQueryTooShort && !isSearching && errorMessage == nil
            && settledQuery == trimmedQuery && results(for: format).isEmpty
    }

    /// La requête a changé. Les derniers résultats restent jusqu'aux suivants :
    /// effacés à chaque touche, ils clignoteraient.
    func queryChanged() {
        // Une espace ajoutée ou retirée au bout ne change pas la recherche.
        guard isQueryTooShort || trimmedQuery != settledQuery || errorMessage != nil else {
            searchTask?.cancel()
            isSearching = false
            return
        }
        search()
    }

    func search() {
        searchTask?.cancel()
        let typed = trimmedQuery
        guard !isQueryTooShort else {
            titles = []
            settledQuery = typed
            errorMessage = nil
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task { [weak self, client] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            do {
                let found = try await Self.fetch(typed, client: client)
                // Une frappe est arrivée entre-temps : cette réponse est périmée.
                guard !Task.isCancelled, let self else { return }
                self.titles = found
                self.errorMessage = nil
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.titles = []
                // Le client dit lui-même la coupure réseau ; tout le reste (une
                // réponse illisible) n'a rien à dire d'utile à l'écran.
                self.errorMessage = (error as? SocialError)?.errorDescription
                    ?? String(localized: "Un souci de notre côté. Réessaie dans un instant.", bundle: .app)
            }
            self?.settledQuery = typed
            self?.isSearching = false
        }
    }

    func reset() {
        searchTask?.cancel()
        searchTask = nil
        query = ""
        titles = []
        settledQuery = ""
        errorMessage = nil
        isSearching = false
    }

    private static func fetch(_ query: String, client: any TitleSearching) async throws -> [MediaItem] {
        #if DEBUG
        if let fixture = DebugFixtures.titles(matching: query) { return fixture }
        #endif
        return try await client.searchTitles(query)
    }
}
