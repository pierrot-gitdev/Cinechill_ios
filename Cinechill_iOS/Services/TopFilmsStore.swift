//
//  TopFilmsStore.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth
import FirebaseFirestore
import Observation

/// Mon top 10 : des films de la galerie, dans l'ordre, que tout le monde voit
/// sur le profil.
///
/// Lu à l'ouverture du profil, jamais avant. Le serveur est seul à l'écrire :
/// il vérifie que chaque film est dans la galerie, et retire du top un film qui
/// la quitte.
@Observable
@MainActor
final class TopFilmsStore {
    static let shared = TopFilmsStore()
    static let limit = 10

    enum Phase { case idle, loading, loaded, failed }

    private(set) var ids: [String] = []
    private(set) var phase: Phase = .idle
    private(set) var isSaving = false
    /// Un rang refusé par le serveur, dit sur l'écran où l'on a déplacé.
    private(set) var failure: String?

    /// Ce que le serveur a : on y revient si une écriture échoue.
    private var confirmed: [String] = []
    private var uid: String?
    private var loadedAt: Date = .distantPast
    private var saveTask: Task<Void, Never>?

    private static let freshness: TimeInterval = 600

    private init() {}

    /// Les films du top, dans l'ordre. Un film retiré de la galerie à l'instant
    /// n'y est déjà plus.
    func films(in library: [GalleryEntry]) -> [MediaItem] {
        #if DEBUG
        if let fixture = DebugFixtures.topFilms { return ids.compactMap { id in fixture.first { $0.id == id } } }
        #endif
        let kept = Dictionary(
            library.filter { !$0.isDisliked }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
        )
        return ids.compactMap { kept[$0]?.mediaItem }
    }

    // MARK: - Lecture

    func loadIfNeeded() async {
        if uid == Auth.auth().currentUser?.uid, phase == .loaded,
           Date.now.timeIntervalSince(loadedAt) < Self.freshness { return }
        await load()
    }

    func load() async {
        guard let owner = Auth.auth().currentUser?.uid else { return }
        if uid != owner {
            saveTask?.cancel()
            (uid, ids, confirmed, phase, isSaving, failure) = (owner, [], [], .idle, false, nil)
        }
        // Une écriture en cours sait mieux que le serveur où l'on en est.
        guard phase != .loading, !isSaving else { return }
        let wasLoaded = phase == .loaded
        if !wasLoaded { phase = .loading }
        do {
            let found = try await read(owner)
            guard uid == owner, !isSaving else { return }
            (ids, confirmed, phase, loadedAt) = (found, found, .loaded, .now)
        } catch {
            guard uid == owner else { return }
            phase = wasLoaded ? .loaded : .failed
        }
    }

    private func read(_ owner: String) async throws -> [String] {
        #if DEBUG
        if let fixture = DebugFixtures.topFilms { return fixture.map(\.id) }
        #endif
        let snapshot = try await Firestore.firestore()
            .collection("users").document(owner)
            .collection("preferences").document("topFilms")
            .getDocument()
        return snapshot.get("ids") as? [String] ?? []
    }

    // MARK: - Écriture

    /// Enregistre un choix. Rend le message à afficher s'il est refusé.
    func save(_ new: [String]) async -> String? {
        saveTask?.cancel()
        let owner = uid
        isSaving = true
        defer { if uid == owner { isSaving = false } }
        do {
            try await write(new)
            guard uid == owner else { return nil }
            (ids, confirmed, phase, loadedAt) = (new, new, .loaded, .now)
            return nil
        } catch {
            return message(for: error)
        }
    }

    /// Un film déplacé ou retiré sur l'écran du top : la ligne est déjà où le
    /// doigt l'a posée. On attend la fin des gestes pour écrire, et l'on
    /// revient à l'ordre du serveur s'il refuse.
    func arrange(_ new: [String]) {
        guard new != ids else { return }
        let owner = uid
        ids = new
        failure = nil
        isSaving = true
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, uid == owner else { return }
            do {
                try await write(new)
                guard !Task.isCancelled, uid == owner else { return }
                confirmed = new
                loadedAt = .now
            } catch {
                guard !Task.isCancelled, uid == owner else { return }
                Haptics.warning()
                ids = confirmed
                failure = message(for: error)
            }
            isSaving = false
        }
    }

    func acknowledgeFailure() { failure = nil }

    private func write(_ new: [String]) async throws {
        #if DEBUG
        if DebugFixtures.topFilms != nil { return try await Task.sleep(for: .milliseconds(600)) }
        #endif
        try await SocialClient().setTopFilms(new)
    }

    private func message(for error: any Error) -> String {
        if case SocialError.notInGallery = error {
            return String(localized: "Un de ces films n'est plus dans ta galerie.", bundle: .app)
        }
        return String(localized: "On n'a pas pu enregistrer ton top 10. Vérifie ta connexion internet.", bundle: .app)
    }
}
