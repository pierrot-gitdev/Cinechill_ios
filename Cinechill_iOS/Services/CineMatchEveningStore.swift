//
//  CineMatchEveningStore.swift
//  Cinechill_iOS
//

import FirebaseAuth
import Foundation

/// La soirée en cours, gardée sur l'appareil.
///
/// Les cinq films et ce qu'on en a dit ne vivaient qu'en mémoire : iOS qui
/// ferme l'app pendant qu'on regarde une bande-annonce ailleurs les perdait.
/// À l'inverse, une app restée ouverte affichait encore « Bon film ! » le
/// lendemain. La soirée se retrouve donc jusqu'au matin, et pas après.
///
/// Rien ne sort de l'appareil.
nonisolated struct CineMatchSavedEvening: Codable, Sendable {
    let startedAt: Date
    let eveningID: String
    let format: String
    let situation: CineMatchSituation
    let addedPlatformIDs: Set<String>
    let removedPlatformIDs: Set<String>
    let films: [CineMatchFilm]
    let currentIndex: Int
    let marks: [Int: CineMatchViewModel.Mark]
    let refusalReasons: [Int: CineMatchRefusalReason]
    let widening: CineMatchWidening?
    let sessionID: String?
    let isReferenceRun: Bool
    let anchor: CineMatchGalleryFilm?
    let secondFilm: CineMatchGalleryFilm?
    let facets: [CineMatchFacet]
    let tweak: CineMatchTweak?
    let style: CineMatchStyle?
    let concludedFilm: CineMatchFilm?
    let launchedAt: Date?
    /// Absent des soirées gardées par une version d'avant janvier 2027.
    var launchAddedSeason: Bool?
    /// Absents eux aussi des soirées gardées par une version plus ancienne.
    var distance: CineMatchDistance?
    var searchesEverywhere: Bool?
}

nonisolated enum CineMatchEveningStore {
    private static let key = "cinematch.evening"

    private struct Stored: Codable {
        let uid: String
        let evening: CineMatchSavedEvening
    }

    static func save(_ evening: CineMatchSavedEvening) {
        guard let uid = Auth.auth().currentUser?.uid,
              let data = try? JSONEncoder().encode(Stored(uid: uid, evening: evening)) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// La soirée à retrouver. `nil`, et effacée, si elle est d'un autre soir ou
    /// d'un autre compte.
    static func load(now: Date = .now) -> CineMatchSavedEvening? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.uid == Auth.auth().currentUser?.uid,
              isSameEvening(stored.evening.startedAt, now)
        else {
            clear()
            return nil
        }
        return stored.evening
    }

    /// Une soirée finit à 5 h du matin, comme pour l'avis du lendemain : un
    /// film lancé à minuit et demi appartient encore à la veille.
    static func isSameEvening(_ first: Date, _ second: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(first.addingTimeInterval(-5 * 3600), inSameDayAs: second.addingTimeInterval(-5 * 3600))
    }
}
