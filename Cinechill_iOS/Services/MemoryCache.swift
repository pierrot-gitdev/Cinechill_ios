//
//  MemoryCache.swift
//  Cinechill_iOS
//

import Foundation

/// Les dernières réponses lues, gardées en mémoire un court moment.
///
/// Les fiches film, série et saison n'avaient aucun cache : rouvrir un film
/// une minute plus tard le redemandait au serveur, et la page d'une saison
/// relisait la série que la page précédente venait de recevoir. Quinze minutes
/// suffisent à un aller-retour entre fiches, sans laisser vieillir les
/// plateformes d'un titre.
actor MemoryCache<Value: Sendable> {
    private struct Entry {
        let value: Value
        let storedAt: ContinuousClock.Instant
    }

    private var entries: [String: Entry] = [:]
    /// Les clés, de la moins récemment lue à la plus récente.
    private var order: [String] = []
    private let capacity: Int
    private let lifetime: Duration

    init(capacity: Int = 50, lifetime: Duration = .seconds(15 * 60)) {
        self.capacity = capacity
        self.lifetime = lifetime
    }

    func value(for key: String) -> Value? {
        guard let entry = entries[key] else { return nil }
        guard ContinuousClock.now - entry.storedAt < lifetime else {
            entries[key] = nil
            order.removeAll { $0 == key }
            return nil
        }
        touch(key)
        return entry.value
    }

    func store(_ value: Value, for key: String) {
        entries[key] = Entry(value: value, storedAt: .now)
        touch(key)
        while order.count > capacity {
            entries[order.removeFirst()] = nil
        }
    }

    private func touch(_ key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }
}
