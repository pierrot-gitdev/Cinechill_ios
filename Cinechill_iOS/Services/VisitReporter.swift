//
//  VisitReporter.swift
//  Cinechill_iOS
//

import FirebaseAuth
import Foundation

/// Signale une visite au serveur, pour les chiffres de l'app.
///
/// Une visite, c'est une ouverture de l'app, ou un retour après au moins
/// 30 minutes d'absence. Passer par une autre app pour répondre à un message
/// n'en est pas une. Le serveur applique la même règle de son côté : une app
/// tuée puis rouverte dans la foulée ne compte pas deux fois.
///
/// L'envoi porte la version de l'app, et le fait qu'elle sait montrer le temps
/// qu'il reste aux films de la watchlist : c'est ce qui met en route les
/// 90 jours pour ce compte, et pas avant que l'app puisse les dire. Il n'est ni attendu ni
/// retenté : une visite perdue ne vaut pas une requête de plus.
@MainActor
enum VisitReporter {
    private static let minimumAbsence: TimeInterval = 30 * 60

    private struct Visit: Encodable {
        let appVersion: String
        var watchlistExpiry = true
    }

    /// Le compte de la dernière visite envoyée depuis le lancement : changer
    /// de compte sans fermer l'app en ouvre une nouvelle.
    private static var reportedUID: String?
    private static var leftAt: Date?

    static func appDidEnterBackground(at date: Date = .now) {
        leftAt = date
    }

    static func appDidBecomeActive(at date: Date = .now) {
        guard let user = Auth.auth().currentUser else { return }
        let absence = leftAt.map { date.timeIntervalSince($0) } ?? 0
        leftAt = nil
        guard reportedUID != user.uid || absence >= minimumAbsence else { return }
        reportedUID = user.uid
        Task { try? await send(for: user) }
    }

    private static func send(for user: User) async throws {
        guard let url = APIEndpoints.recordVisit() else { return }
        let token = try await user.getIDToken()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(Visit(appVersion: version))
        _ = try await URLSession.shared.data(for: request)
    }
}
