//
//  SagaLibrary.swift
//  Cinechill_iOS
//

import Foundation

/// Les sagas de la galerie, gardées une semaine sur le téléphone : ouvrir la
/// galerie ne redemande que celles qu'on ne connaît pas encore.
actor SagaLibrary {
    /// Ce que le serveur accepte en une fois.
    private static let perCall = 50
    private static let maxAge: TimeInterval = 7 * 24 * 3600

    private struct Stored: Codable {
        let saga: Saga
        let storedAt: Date
    }

    private let client: any SagaFetching
    private let cache = DiskCache(name: "sagas", defaultTTL: 180 * 24 * 3600)
    private var known: [Int: Stored] = [:]
    /// La langue des titres gardés en mémoire.
    private var language: String?

    init(client: any SagaFetching = BackendSagaClient()) {
        self.client = client
    }

    /// Ce qu'on a déjà, sans rien demander.
    func stored(language: String) async -> [Int: Saga] {
        await open(language: language)
        return known.mapValues(\.saga)
    }

    /// Demande celles qui manquent ou qui datent, et rend tout ce qu'on sait.
    /// Lève une erreur si un des appels échoue ; les autres sont gardés.
    func refresh(_ ids: Set<Int>, language: String) async throws -> [Int: Saga] {
        await open(language: language)
        let needed = ids.filter { id in
            known[id].map { Date.now.timeIntervalSince($0.storedAt) > Self.maxAge } ?? true
        }.sorted()
        guard !needed.isEmpty else { return known.mapValues(\.saga) }

        let client = client
        let batches = stride(from: 0, to: needed.count, by: Self.perCall).map {
            Array(needed[$0 ..< min($0 + Self.perCall, needed.count)])
        }
        var failure: (any Error)?
        for batch in batches {
            do {
                let sagas = try await client.sagas(ids: batch)
                // La langue a pu changer pendant l'attente.
                guard self.language == language else { throw CancellationError() }
                for saga in sagas { known[saga.id] = Stored(saga: saga, storedAt: .now) }
            } catch {
                failure = error
                break
            }
        }
        // Après un changement de langue, `known` porte les titres de la nouvelle.
        if self.language == language, let data = try? JSONEncoder().encode(known) {
            await cache.store(data, for: language)
        }
        if let failure { throw failure }
        return known.mapValues(\.saga)
    }

    private func open(language: String) async {
        guard self.language != language else { return }
        let data = await cache.read(for: language)?.data
        known = data.flatMap { try? JSONDecoder().decode([Int: Stored].self, from: $0) } ?? [:]
        self.language = language
    }
}
