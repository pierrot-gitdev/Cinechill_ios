//
//  AppReviewPrompt.swift
//  Cinechill_iOS
//

import Foundation
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

/// La demande d'avis sur l'App Store, une semaine après la création du compte.
///
/// Sept jours : assez pour avoir lancé un CinéMatch et rempli un peu sa
/// galerie, donc pour avoir un avis. Avant, on ne demanderait qu'une note de
/// première impression.
///
/// iOS décide seul d'afficher ou non la fenêtre (trois fois par an au plus, et
/// jamais en TestFlight) et ne dit pas s'il l'a fait. On ne compte donc pas les
/// avis : on retient seulement qu'on a demandé, pour ne pas redemander à chaque
/// ouverture. Une nouvelle demande n'est permise qu'à une version suivante de
/// l'app, et pas avant quatre mois.
enum AppReviewPrompt {
    private static let firstAskDelay: TimeInterval = 7 * 24 * 3600
    private static let minimumGap: TimeInterval = 120 * 24 * 3600

    private static let askedVersionKey = "appReview.askedVersion"
    private static let askedAtKey = "appReview.askedAt"

    /// La demande est-elle due maintenant.
    static var isDue: Bool {
        guard let createdAt = accountCreatedAt,
              Date.now.timeIntervalSince(createdAt) >= firstAskDelay else { return false }
        let defaults = UserDefaults.standard
        guard let askedVersion = defaults.string(forKey: askedVersionKey) else { return true }
        guard askedVersion != currentVersion else { return false }
        let askedAt = defaults.object(forKey: askedAtKey) as? Date ?? .distantPast
        return Date.now.timeIntervalSince(askedAt) >= minimumGap
    }

    /// À appeler au moment où l'on demande l'avis à iOS.
    static func markAsked() {
        let defaults = UserDefaults.standard
        defaults.set(currentVersion, forKey: askedVersionKey)
        defaults.set(Date.now, forKey: askedAtKey)
    }

    private static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// La date de création du compte Firebase : la même sur tous les appareils
    /// du compte, et elle survit à une réinstallation.
    private static var accountCreatedAt: Date? {
#if canImport(FirebaseAuth)
        Auth.auth().currentUser?.metadata.creationDate
#else
        nil
#endif
    }
}
