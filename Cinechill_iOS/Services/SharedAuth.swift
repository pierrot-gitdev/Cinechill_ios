//
//  SharedAuth.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth
import OSLog

/// La session Firebase rangée dans un trousseau que l'extension de partage
/// peut lire.
///
/// L'extension « Partager vers Cinechill » doit appeler le serveur au nom de
/// l'utilisateur, sans lui redemander de se connecter. Firebase garde la
/// session dans le trousseau, par défaut dans celui de l'app seule. On la
/// déplace dans le groupe `…Cinechill-iOS.shared`, déclaré dans les
/// entitlements de l'app et de l'extension.
///
/// **La migration.** Changer de groupe ne déplace rien : juste après
/// `useUserAccessGroup`, Firebase relit le nouveau groupe, vide, et
/// `currentUser` passe à `nil`. On retient donc l'utilisateur avant, et on le
/// réécrit dans le nouveau groupe avec `updateCurrentUser`. Cette méthode est
/// asynchrone : tant qu'elle n'a pas rendu la main, `AuthService` attend
/// (`ready()`), pour ne pas montrer l'écran de connexion à quelqu'un qui est
/// connecté. Si elle échoue, on revient à l'ancien trousseau, que le
/// changement de groupe n'a pas effacé : l'utilisateur reste connecté et
/// seule l'extension ne marchera pas.
///
/// Ça ne se produit qu'une fois, au premier lancement de la version qui
/// apporte l'extension. Aux lancements suivants, la session est déjà dans le
/// groupe partagé et `currentUser` ne passe jamais par `nil`.
enum SharedAuth {
    /// Le préfixe d'équipe est écrit en dur : Firebase veut le nom complet du
    /// groupe, et le `$(AppIdentifierPrefix)` des entitlements n'existe pas à
    /// l'exécution. Il doit rester identique dans l'extension
    /// (`ShareSession.accessGroup`).
    static let accessGroup = "S9Y623749M.com.devpierre.Cinechill-iOS.shared"

    @MainActor private static var migration: Task<Void, Never>?

    private static let log = Logger(subsystem: "com.devpierre.Cinechill-iOS", category: "SharedAuth")

    /// À appeler juste après `FirebaseApp.configure()`, avant que quiconque
    /// n'écoute l'état de connexion.
    @MainActor
    static func adopt() {
        let auth = Auth.auth()
        let previous = auth.currentUser
        do {
            try auth.useUserAccessGroup(accessGroup)
        } catch {
            // Entitlement absent du profil de signature : l'app garde son
            // trousseau privé, et l'extension trouvera une session vide.
            log.error("useUserAccessGroup failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard let previous, auth.currentUser == nil else { return }

        migration = Task {
            do {
                try await auth.updateCurrentUser(previous)
            } catch {
                log.error("session migration failed: \(error.localizedDescription, privacy: .public)")
                try? auth.useUserAccessGroup(nil)
            }
        }
    }

    /// Rend la main quand la session est à sa place.
    @MainActor
    static func ready() async {
        await migration?.value
    }
}
