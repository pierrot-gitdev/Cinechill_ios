//
//  AccountMerge.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth
import FirebaseCore

/// Deux galeries à réunir : celle du téléphone, sans compte, et celle d'un
/// compte Apple, Google ou email retrouvé en voulant sauvegarder ses films.
///
/// Le compte retrouvé (`existing`) est ouvert dans une seconde instance de
/// Firebase. La session de l'app reste celle du téléphone (`phone`) tant que
/// la personne n'a pas répondu : la galerie, le Hall et les notifications
/// suivent cette session, et passeraient sinon d'un compte à l'autre derrière
/// la question. Fermer l'app au milieu ne change donc rien non plus.
///
/// Le jeton du téléphone prouve au serveur que ses films sont bien à la
/// personne : il n'accepte de vider un compte que sur présentation de son
/// propre jeton.
@MainActor
final class AccountMerge: Identifiable {
    let id = UUID()
    let phone: FirebaseAuth.User
    let existing: FirebaseAuth.User

    /// Ce que contient chaque galerie, compté par le serveur.
    private(set) var phoneGallery = Gallery()
    private(set) var existingGallery = Gallery()
    /// Le profil public du téléphone, qui ne suit pas dans l'autre compte.
    private(set) var phoneProfile: Profile?
    /// Une réunion a été demandée : sans réponse, on ne sait plus si le
    /// compte du téléphone existe encore.
    private(set) var wasRequested = false

    struct Gallery {
        var films = 0
        var series = 0
        var isEmpty: Bool { films == 0 && series == 0 }
    }

    struct Profile {
        let handle: String
        let followers: Int
    }

    /// Rien à demander quand une des deux galeries est vide, sauf si un
    /// pseudo disparaît.
    var needsAnswer: Bool {
        phoneProfile != nil || !(phoneGallery.isEmpty || existingGallery.isEmpty)
    }

    init(phone: FirebaseAuth.User, existing: FirebaseAuth.User) {
        self.phone = phone
        self.existing = existing
    }

    private static let appName = "cinechill-merge"

    /// Ouvre le compte retrouvé à côté de celui du téléphone.
    static func open(with credential: AuthCredential, phone: FirebaseAuth.User) async throws -> AccountMerge {
        if FirebaseApp.app(name: appName) == nil, let options = FirebaseApp.app()?.options {
            FirebaseApp.configure(name: appName, options: options)
        }
        guard let app = FirebaseApp.app(name: appName) else { throw URLError(.unknown) }
        let result = try await Auth.auth(app: app).signIn(with: credential)
        return AccountMerge(phone: phone, existing: result.user)
    }

    /// Referme la seconde instance. L'instance elle-même reste configurée :
    /// le compte retrouvé, une fois passé dans la session de l'app, s'y réfère
    /// encore jusqu'au prochain lancement.
    static func close() {
        guard let app = FirebaseApp.app(name: appName) else { return }
        try? Auth.auth(app: app).signOut()
    }

    /// Compte les titres des deux côtés, sans rien changer.
    func preview() async throws {
        let data = try await post(commit: false)
        let counts = try JSONDecoder().decode(Counts.self, from: data)
        phoneGallery = Gallery(films: counts.fromFilms, series: counts.fromSeries ?? 0)
        existingGallery = Gallery(films: counts.toFilms, series: counts.toSeries ?? 0)
        phoneProfile = counts.fromHandle.map { Profile(handle: $0, followers: counts.fromFollowers ?? 0) }
    }

    /// Ajoute les films du téléphone au compte retrouvé ; le serveur garde
    /// ce que le compte retrouvé avait déjà, puis efface le compte du
    /// téléphone.
    ///
    /// Rejouée après une réponse perdue, la demande trouve le compte du
    /// téléphone déjà effacé (`invalid_source`) : la réunion a eu lieu.
    func commit() async throws {
        wasRequested = true
        do {
            _ = try await post(commit: true)
        } catch MergeError.sourceGone {
            return
        }
    }

    enum PhoneState { case alive, gone, unknown }

    /// Le compte du téléphone existe-t-il encore ? À savoir avant d'y rester :
    /// la réunion a pu aboutir sans que la réponse arrive.
    func phoneState() async -> PhoneState {
        guard wasRequested else { return .alive }
        do {
            try await phone.reload()
            return .alive
        } catch let error as NSError where Self.accountGone.contains(error.code) {
            return .gone
        } catch {
            return .unknown
        }
    }

    private struct Counts: Decodable {
        let fromFilms: Int
        let toFilms: Int
        // Absents d'un serveur d'avant janvier 2027.
        let fromSeries: Int?
        let toSeries: Int?
        let fromHandle: String?
        let fromFollowers: Int?
    }

    private enum MergeError: Error { case sourceGone }

    /// Le jeton du compte du téléphone, toujours neuf avant de réunir : la
    /// question peut rester une heure à l'écran, et le serveur répond à un
    /// jeton périmé comme à un compte effacé. On croirait alors la réunion
    /// faite, et les films resteraient dans un compte que plus rien n'ouvre.
    private func phoneToken(fresh: Bool) async throws -> String {
        do {
            return try await phone.getIDToken(forcingRefresh: fresh)
        } catch let error as NSError where Self.accountGone.contains(error.code) {
            throw MergeError.sourceGone
        }
    }

    private static var accountGone: Set<Int> {
        [
            AuthErrorCode.userNotFound.rawValue,
            AuthErrorCode.userTokenExpired.rawValue,
            AuthErrorCode.invalidUserToken.rawValue,
        ]
    }

    private func post(commit: Bool) async throws -> Data {
        guard let url = APIEndpoints.mergeAccount() else { throw URLError(.badURL) }
        let token = try await existing.getIDToken()
        let phoneToken = try await self.phoneToken(fresh: commit)

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fromIdToken": phoneToken,
            "commit": commit,
        ])
        // La copie d'une grande galerie prend du temps côté serveur.
        request.timeoutInterval = 90

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        // Un 401 peut aussi viser le jeton du compte retrouvé : seul le nom
        // de l'erreur dit que le compte du téléphone n'existe plus.
        if commit, http.statusCode == 401,
           let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           body["error"] as? String == "invalid_source" {
            throw MergeError.sourceGone
        }
        guard (200...299).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return data
    }
}
