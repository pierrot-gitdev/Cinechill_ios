//
//  SessionRestore.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth
import Security
import OSLog

/// Retrouver ses films sur un nouvel iPhone, sans compte.
///
/// Un compte sans compte n'a ni email ni mot de passe : sa seule clé est la
/// session rangée sur le téléphone. Pour qu'elle survive à un changement de
/// téléphone, le serveur délivre une clé de récupération, que l'app range
/// dans le trousseau iCloud. Elle arrive sur le nouvel iPhone avec les mots
/// de passe de la personne ; à la première ouverture, faute de session,
/// l'app la présente au serveur, qui la change en session.
///
/// **Pourquoi pas la synchronisation de session de Firebase**
/// (`shareAuthStateAcrossDevices`) : elle ferait suivre la session elle-même,
/// à chaque écriture et sur tous les appareils du même compte iCloud. Un iPad
/// et un iPhone ouverts sur deux comptes Cinechill différents finiraient par
/// s'écraser l'un l'autre, et personne ne pourrait plus se déconnecter pour
/// revenir au sien. La clé, elle, n'est lue que par un téléphone qui n'a
/// encore aucune session : elle ne remplace jamais rien.
///
/// Sans trousseau iCloud, la clé reste sur le téléphone, et sert encore à
/// une réinstallation : le trousseau survit à la suppression de l'app.
enum SessionRestore {
    private static let service = "com.devpierre.Cinechill-iOS.restore"
    private static let log = Logger(subsystem: "com.devpierre.Cinechill-iOS", category: "SessionRestore")

    private struct Stored {
        let uid: String
        let key: String
        let savedAt: Date
    }

    // MARK: - À l'ouverture

    private enum Attempt { case opened, unknownKey, failed }

    /// Ce qu'a donné la reprise. `unreachable` n'est pas `nothing` : une
    /// galerie existe, et le serveur n'a pas répondu. Confondus, l'app ouvrait
    /// un compte vide et ne reparlait plus jamais de l'ancien.
    enum Outcome { case opened, nothing, unreachable }

    /// Entre dans le compte dont la clé est au trousseau, le plus récent
    /// d'abord. Une clé que le serveur ne connaît plus (compte supprimé ou
    /// réuni à un autre) est oubliée, et la suivante essayée.
    static func restore() async -> Outcome {
        guard Auth.auth().currentUser == nil else { return .nothing }
        for stored in readAll() {
            switch await open(stored) {
            case .opened: return .opened
            case .unknownKey: forget(uid: stored.uid)
            case .failed: return .unreachable
            }
        }
        return .nothing
    }

    private static func open(_ stored: Stored) async -> Attempt {
        guard let url = APIEndpoints.restoreSession() else { return .failed }
        do {
            var request = await URLRequest(backend: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["key": stored.key])
            // L'ouverture attend cette réponse : on ne la fait pas durer.
            request.timeoutInterval = 8
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failed }
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            // Le nom de l'erreur, et non le seul 404 : une route pas encore
            // déployée répond 404 aussi, et la clé serait perdue.
            if http.statusCode == 404, body?["error"] as? String == "unknown_key" {
                return .unknownKey
            }
            guard (200...299).contains(http.statusCode),
                  let token = body?["customToken"] as? String
            else { return .failed }
            _ = try await Auth.auth().signIn(withCustomToken: token)
            return .opened
        } catch {
            log.error("restore failed: \(error.localizedDescription, privacy: .public)")
            return .failed
        }
    }

    // MARK: - Pour le compte ouvert

    /// Demande une clé au serveur si le trousseau n'en a pas pour ce compte.
    /// Appelé à chaque changement de compte. Une clé par compte : deux
    /// appareils ouverts sur deux comptes se la reprendraient sans cesse.
    static func ensureKey() async {
        guard let user = Auth.auth().currentUser else { return }
        if readAll().contains(where: { $0.uid == user.uid }) { return }
        // Trousseau fermé, on ne demande rien : le serveur ne garde que cinq
        // clés par compte, et une clé perdue à chaque lancement chasserait
        // celles des autres appareils.
        guard canWrite(), let url = APIEndpoints.issueRestoreKey() else { return }
        do {
            let token = try await user.getIDToken()
            var request = await URLRequest(backend: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.httpBody = Data("{}".utf8)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let body = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let key = body["key"] as? String,
                  // Le compte a pu changer pendant l'aller-retour.
                  Auth.auth().currentUser?.uid == user.uid
            else { return }
            write(key: key, uid: user.uid)
        } catch {
            // Sans clé, rien ne casse : on réessaiera au prochain lancement.
            log.error("issue failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Le compte n'existe plus : sa clé ne doit plus rien rouvrir, ni ici ni
    /// sur un autre iPhone.
    static func forget(uid: String) {
        SecItemDelete(query(uid: uid) as CFDictionary)
    }

    // MARK: - Le trousseau

    /// Synchronisée par iCloud quand la personne l'a activé : c'est ce qui la
    /// fait arriver sur un nouvel iPhone.
    private static var allKeys: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: true,
        ]
    }

    private static func query(uid: String) -> [String: Any] {
        var query = allKeys
        query[kSecAttrAccount as String] = uid
        return query
    }

    private static func readAll() -> [Stored] {
        var lookup = allKeys
        lookup[kSecReturnData as String] = true
        lookup[kSecReturnAttributes as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: AnyObject?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]]
        else { return [] }
        return items.compactMap { item -> Stored? in
            guard let uid = item[kSecAttrAccount as String] as? String,
                  let data = item[kSecValueData as String] as? Data,
                  let key = String(data: data, encoding: .utf8)
            else { return nil }
            let savedAt = item[kSecAttrModificationDate as String] as? Date ?? .distantPast
            return Stored(uid: uid, key: key, savedAt: savedAt)
        }
        .sorted { $0.savedAt > $1.savedAt }
    }

    /// Une entrée d'essai, posée puis retirée.
    private static func canWrite() -> Bool {
        let probe = "probe"
        guard write(key: probe, uid: probe) else { return false }
        forget(uid: probe)
        return true
    }

    @discardableResult
    private static func write(key: String, uid: String) -> Bool {
        forget(uid: uid)
        var item = query(uid: uid)
        item[kSecValueData as String] = Data(key.utf8)
        // Lisible après le premier déverrouillage, comme la session.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess { log.error("keychain write failed: \(status, privacy: .public)") }
        return status == errSecSuccess
    }
}
