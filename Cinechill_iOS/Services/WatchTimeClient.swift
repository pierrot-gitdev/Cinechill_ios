//
//  WatchTimeClient.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth

/// Demande au serveur de compléter les durées de ma galerie.
nonisolated struct WatchTimeClient: Sendable {
    struct Progress: Decodable, Sendable {
        let filled: Int
        let remaining: Int
    }

    func fill() async throws -> Progress {
        guard let url = await APIEndpoints.fillWatchTime(),
              let user = Auth.auth().currentUser else { throw URLError(.userAuthenticationRequired) }
        let token = try await user.getIDToken()

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data("{}".utf8)
        request.timeoutInterval = 70

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Progress.self, from: data)
    }
}
