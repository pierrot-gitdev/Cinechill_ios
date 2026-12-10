//
//  CrashReporting.swift
//  Cinechill_iOS
//

import FirebaseAuth
import FirebaseCrashlytics

/// Les rapports de crash, envoyés à Firebase Crashlytics.
///
/// Crashlytics démarre seul avec `FirebaseApp.configure()` dès qu'il est lié
/// à l'app : un crash est enregistré sur l'appareil, puis envoyé au lancement
/// suivant. Ce type n'ajoute qu'une chose, l'uid Firebase du compte connecté.
/// Un retour du genre « ça a crashé hier soir » se retrouve alors dans la
/// console en cherchant l'uid de la personne. Ni e-mail ni nom : l'uid suffit,
/// et la console Firebase relie déjà l'uid au compte.
///
/// Les builds lancés depuis Xcode n'envoient rien d'utile : le débogueur
/// attrape le crash avant Crashlytics. Pour tester, lancer l'app depuis
/// l'écran d'accueil, sans Xcode attaché.
enum CrashReporting {
    /// Gardé pour la durée du processus : l'écouteur vit aussi longtemps.
    private static var authHandle: AuthStateDidChangeListenerHandle?

    /// À appeler une fois, juste après `FirebaseApp.configure()`.
    static func start() {
        guard authHandle == nil else { return }
        authHandle = Auth.auth().addStateDidChangeListener { _, user in
            // Une chaîne vide efface l'identifiant à la déconnexion : le crash
            // suivant n'est pas attribué au compte précédent.
            Crashlytics.crashlytics().setUserID(user?.uid ?? "")
        }
    }
}
