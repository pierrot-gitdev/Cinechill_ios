//
//  ShareModel.swift
//  CinechillShare
//

import Foundation
import Observation
import UniformTypeIdentifiers

/// L'état de la feuille de partage, de la lecture du lien à l'ajout.
@Observable
final class ShareModel {
    enum Phase: Equatable {
        /// On lit le lien et la légende.
        case reading
        /// Aucune session dans le trousseau partagé.
        case signedOut
        /// Pas de lien TikTok : une autre application, ou un lien d'ailleurs.
        case notTikTok
        /// Les films proposés, et la recherche à la main.
        case choosing
        case finished(ShareOutcome)
        case failed
    }

    private(set) var phase: Phase = .reading
    private(set) var resolution: ShareResolution = .empty
    /// Le film en cours d'ajout : sa ligne montre l'attente, les autres ne
    /// répondent plus au toucher.
    private(set) var addingID: String?
    /// L'ajout a échoué : la ligne reste là, avec un message.
    private(set) var addFailed = false

    /// Ce qui est tapé dans le champ de recherche. Vide, la liste montre les
    /// films lus dans la vidéo.
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            scheduleSearch()
        }
    }
    private(set) var searchResults: [ShareCandidate] = []
    private(set) var isSearching = false
    private(set) var searchFailed = false

    private let client = ShareClient()
    private let context: NSExtensionContext?
    /// Dans l'app, la feuille se ferme par ce rappel : il n'y a pas de
    /// contexte d'extension à terminer.
    private let onClose: (() -> Void)?
    /// Le lien collé dans l'app, à la place de ce que partage une extension.
    private let pastedURL: URL?
    private var searchTask: Task<Void, Never>?
    private var sharedURL: URL?
    private var sharedText: String?

    init(context: NSExtensionContext?) {
        self.context = context
        self.onClose = nil
        self.pastedURL = nil
    }

    /// La même feuille, ouverte depuis l'app sur un lien collé.
    init(pastedURL: URL, onClose: @escaping () -> Void) {
        self.context = nil
        self.onClose = onClose
        self.pastedURL = pastedURL
    }

    #if DEBUG
    /// Pour les aperçus : un état posé d'avance, sans extension ni réseau.
    init(preview resolution: ShareResolution, phase: Phase) {
        self.context = nil
        self.onClose = nil
        self.pastedURL = nil
        self.resolution = resolution
        self.phase = phase
    }
    #endif

    /// Ce que la liste montre : la recherche dès qu'on tape, la vidéo sinon.
    var shownCandidates: [ShareCandidate] {
        isQuerying ? searchResults : resolution.candidates
    }

    var isQuerying: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
    }

    // MARK: - Le déroulé

    func start() {
        Task { await read() }
    }

    func retry() {
        phase = .reading
        Task { await resolve() }
    }

    private func read() async {
        guard ShareSession.isSignedIn else {
            phase = .signedOut
            return
        }
        if let pastedURL {
            sharedURL = TikTokLink.normalized(pastedURL)
        } else {
            let input = await Self.sharedInput(from: context)
            sharedURL = input.url.flatMap(TikTokLink.normalized)
            sharedText = input.text
        }
        await resolve()
    }

    private func resolve() async {
        guard let sharedURL else {
            phase = .notTikTok
            return
        }
        do {
            resolution = try await client.resolve(url: sharedURL, text: sharedText)
            phase = .choosing
        } catch ShareFailure.signedOut {
            phase = .signedOut
        } catch ShareFailure.unsupportedLink {
            phase = .notTikTok
        } catch {
            phase = .failed
        }
    }

    func add(_ candidate: ShareCandidate) {
        guard addingID == nil else { return }
        addingID = candidate.id
        addFailed = false
        Task {
            do {
                let outcome = try await client.add(
                    candidate,
                    sourceURL: resolution.sourceURL,
                    author: resolution.author
                )
                addingID = nil
                phase = .finished(outcome)
                // Le temps de lire la confirmation, puis la feuille se ferme
                // seule : on revient à la vidéo.
                try? await Task.sleep(for: .seconds(1.6))
                close()
            } catch ShareFailure.signedOut {
                addingID = nil
                phase = .signedOut
            } catch {
                addingID = nil
                addFailed = true
            }
        }
    }

    func close() {
        searchTask?.cancel()
        if let onClose {
            onClose()
        } else {
            context?.completeRequest(returningItems: nil)
        }
    }

    func cancel() {
        searchTask?.cancel()
        if let onClose {
            onClose()
        } else {
            context?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
        }
    }

    // MARK: - La recherche à la main

    private func scheduleSearch() {
        searchTask?.cancel()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else {
            searchResults = []
            isSearching = false
            searchFailed = false
            return
        }
        isSearching = true
        searchFailed = false
        searchTask = Task {
            // On attend que la frappe se pose : une requête par lettre
            // ferait clignoter la liste.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            do {
                let results = try await client.search(text)
                guard !Task.isCancelled else { return }
                searchResults = results
                isSearching = false
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                searchResults = []
                isSearching = false
                searchFailed = true
            }
        }
    }

    // MARK: - Ce que l'application d'origine a partagé

    private struct SharedInput {
        let url: URL?
        let text: String?
    }

    /// TikTok partage un lien, parfois accompagné de texte. D'autres
    /// applications ne partagent que du texte, où un lien peut se cacher. On
    /// garde le premier lien web et le premier texte trouvés.
    private static func sharedInput(from context: NSExtensionContext?) async -> SharedInput {
        var url: URL?
        var text: String?
        let items = context?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        for item in items {
            if text == nil, let content = item.attributedContentText?.string, !content.isEmpty {
                text = content
            }
            for provider in item.attachments ?? [] {
                if url == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    let loaded = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier)
                    url = webURL(from: loaded)
                } else if text == nil, provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    let loaded = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier)
                    text = loaded as? String
                }
            }
        }
        if url == nil, let text {
            url = firstWebURL(in: text)
        }
        return SharedInput(url: url, text: text)
    }

    private static func webURL(from loaded: Any?) -> URL? {
        let candidate: URL? = switch loaded {
        case let url as URL: url
        case let string as String: URL(string: string)
        case let data as Data: URL(dataRepresentation: data, relativeTo: nil)
        default: nil
        }
        guard let candidate, ["http", "https"].contains(candidate.scheme?.lowercased() ?? "") else { return nil }
        return candidate
    }

    private static func firstWebURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range)
            .compactMap(\.url)
            .first { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
    }
}
