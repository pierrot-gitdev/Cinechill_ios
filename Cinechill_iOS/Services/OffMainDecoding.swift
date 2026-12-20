//
//  OffMainDecoding.swift
//  Cinechill_iOS
//

import Foundation

/// Décode une réponse du serveur hors du fil principal.
///
/// Le module est isolé au fil principal par défaut, et une fonction `async`
/// s'exécute là où on l'appelle : chaque réponse était donc décodée sur le fil
/// de l'interface, pendant les transitions qu'elle venait nourrir. Le type
/// décodé doit être `nonisolated` pour que son `Decodable` soit utilisable
/// ici.
nonisolated enum OffMainDecoding {
    @concurrent
    static func decode<T: Decodable & Sendable>(_ type: T.Type, from data: Data) async throws -> T {
        try JSONDecoder().decode(T.self, from: data)
    }
}
