//
//  BadgesViewModel.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth

/// La dernière réponse du serveur, et l'état de la bibliothèque à ce moment-là.
/// Gardée d'un lancement à l'autre : c'est la référence qui dit si un badge a
/// pu tomber depuis.
private struct BadgeSnapshot: Codable {
    let uid: String
    let progress: [BadgeProgress]
    let galleryCount: Int
    let watchlistCount: Int?
    /// La plus longue watchlist jamais signalée au serveur, qui n'en tient le
    /// record que pendant ses évaluations.
    let watchlistPeak: Int
    let decisions: Int
    let language: String
    let date: Date
}

@Observable
@MainActor
final class BadgesViewModel {
    enum Filter: String, CaseIterable, Identifiable {
        case all, unlocked, locked, secret
        var id: String { rawValue }

        var label: String {
            switch self {
            case .all: String(localized: "Tous", bundle: .app)
            case .unlocked: String(localized: "Obtenus", bundle: .app)
            case .locked: String(localized: "À débloquer", bundle: .app)
            case .secret: String(localized: "Secrets", bundle: .app)
            }
        }
    }

    /// Ce qu'il y a à célébrer : un badge tout juste décroché, ou une
    /// distinction tout juste décernée. Deux causes distinctes, un seul
    /// mécanisme d'affichage, mais deux échelles de carte : c'est cette
    /// différence qui fait qu'un rang ne se confond pas avec une citation.
    enum Celebration: Identifiable, Equatable {
        /// `unlockedBy` : le film qui l'a fait tomber, quand le serveur le sait.
        case badge(Badge, unlockedBy: BadgeTrigger? = nil)
        case distinction(Distinction)

        var id: String {
            switch self {
            case .badge(let badge, _): "badge-\(badge.id)"
            case .distinction(let distinction): "distinction-\(distinction.rawValue)"
            }
        }
    }

    var filter: Filter = .all

    private(set) var progressByID: [String: BadgeProgress] = [:]
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    /// Célébrations en attente d'affichage, une à la fois — le sommet de la
    /// file est ce que l'écran doit montrer maintenant.
    private(set) var pendingCelebrations: [Celebration] = []

    private let client: any BadgesFetching

    /// Une vérification est en cours : celle qu'on demande pendant ce temps
    /// est rejouée juste après, au lieu d'être perdue. Sans ça, un film rangé
    /// pendant l'aller-retour attendait le film suivant pour être compté, et
    /// sa félicitation arrivait une carte plus tard encore.
    private var isChecking = false
    private var recheckFacts: BadgeFacts?

    /// Dernière taille de galerie connue, pour détecter le passage d'une
    /// distinction à la suivante. `nil` tant qu'aucune référence n'a été posée.
    private var lastKnownGalleryCount: Int?
    /// `true` après la toute première évaluation de la session — avant ça, on
    /// pose une référence, on ne célèbre rien : sans quoi le premier
    /// chargement ferait passer chaque badge déjà obtenu pour un déblocage
    /// à l'instant, et la distinction de départ pour une promotion.
    private var hasEstablishedBaseline = false

    private var snapshot: BadgeSnapshot?

    private static let snapshotKey = "badges.snapshot"
    private static let decisionsKey = "badges.decisions"
    static var accountScopedKeys: [String] { [snapshotKey, decisionsKey] }

    /// Le nombre de films publié sur le profil ne se met à jour que pendant une
    /// évaluation : au-delà de vingt-cinq films, on évalue quoi qu'il arrive.
    private static let maxFilmsBetweenChecks = 25
    /// La longueur que la watchlist doit avoir atteinte pour que la vider
    /// compte, fixée par le serveur.
    private static let watchlistPeakTarget = 15
    private static let profileFreshness: TimeInterval = 3600

    /// Les cartes tranchées dans Découvrir depuis toujours, sur ce téléphone.
    /// Seul l'écart entre deux évaluations sert.
    private static var decisions: Int { UserDefaults.standard.integer(forKey: decisionsKey) }

    static func noteDecision() {
        UserDefaults.standard.set(decisions + 1, forKey: decisionsKey)
        NotificationCenter.default.post(name: decisionNoted, object: nil)
    }

    /// Une carte de plus : « Le Trieur » se gagne aussi sur un « Passer », qui
    /// n'ajoute aucun film.
    static let decisionNoted = Notification.Name("badges.decisionNoted")

    /// Le badge des cartes tranchées a pu tomber. Demandé à chaque carte : rien
    /// n'est compté d'autre.
    var isSorterDue: Bool {
        guard hasEstablishedBaseline, let snapshot,
              let sorter = snapshot.progress.first(where: { $0.id == "sorter" }), !sorter.unlocked else { return false }
        return sorter.current + Self.decisions - snapshot.decisions >= sorter.target
    }

    init(client: any BadgesFetching = BackendBadgesClient()) {
        self.client = client
    }

    var unlockedCount: Int {
        BadgeCatalog.all.filter { progress(for: $0).unlocked }.count
    }

    var totalCount: Int { BadgeCatalog.all.count }

    /// Le serveur a répondu au moins une fois : les comptes affichés sont vrais.
    var hasProgress: Bool { !progressByID.isEmpty }

    var currentCelebration: Celebration? { pendingCelebrations.first }

    /// Les badges obtenus, les plus récents d'abord — c'est ce qu'on montre en
    /// vitrine sur le profil.
    var showcase: [Badge] {
        BadgeCatalog.all
            .filter { progress(for: $0).unlocked }
            .sorted { left, right in
                let l = progress(for: left).unlockedAt ?? .distantPast
                let r = progress(for: right).unlockedAt ?? .distantPast
                return l > r
            }
    }

    var filteredBadges: [Badge] {
        BadgeCatalog.all.filter { badge in
            let state = progress(for: badge)
            switch filter {
            case .all: return true
            case .unlocked: return state.unlocked
            case .locked: return !state.unlocked
            case .secret: return badge.isSecret
            }
        }
    }

    func progress(for badge: Badge) -> BadgeProgress {
        progressByID[badge.id] ?? .locked(id: badge.id)
    }

    /// Vrai si l'état des badges vient d'être relu sur le serveur.
    ///
    /// C'est ici que se fêtent les badges gagnés, d'où que vienne la relecture :
    /// le profil ouvert avant l'annonce la faisait perdre.
    @discardableResult
    private func refresh(_ facts: BadgeFacts) async -> Bool {
        guard !isLoading, let uid = Auth.auth().currentUser?.uid else { return false }
        let decisions = Self.decisions
        let language = AppLanguage.current.tmdbTag
        isLoading = true
        defer { isLoading = false }
        do {
            let states = try await client.evaluate()
            guard Auth.auth().currentUser?.uid == uid else { return false }
            let before = progressByID
            progressByID = Dictionary(
                states.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            // Sans référence, tout ce qui est déjà obtenu paraîtrait gagné.
            if hasEstablishedBaseline { celebrateNew(since: before) }
            errorMessage = nil
            keep(BadgeSnapshot(
                uid: uid,
                progress: states,
                galleryCount: facts.films.count,
                watchlistCount: facts.watchlistCount,
                watchlistPeak: max(snapshot?.watchlistPeak ?? 0, facts.watchlistCount ?? 0),
                decisions: decisions,
                language: language,
                date: .now
            ))
            return true
        } catch {
            errorMessage = String(localized: "Impossible de mettre à jour tes badges.", bundle: .app)
            return false
        }
    }

    /// À l'ouverture du profil : ne redemande que si quelque chose a bougé
    /// depuis la dernière réponse.
    func refreshIfNeeded(_ facts: BadgeFacts) async {
        restoreSnapshot()
        if let snapshot, errorMessage == nil,
           snapshot.galleryCount == facts.films.count,
           snapshot.watchlistCount == facts.watchlistCount,
           snapshot.decisions == Self.decisions,
           snapshot.language == AppLanguage.current.tmdbTag,
           Date.now.timeIntervalSince(snapshot.date) < Self.profileFreshness {
            return
        }
        await refresh(facts)
    }

    // MARK: - Faut-il appeler le serveur ?

    private func keep(_ fresh: BadgeSnapshot) {
        snapshot = fresh
        if let data = try? JSONEncoder().encode(fresh) {
            UserDefaults.standard.set(data, forKey: Self.snapshotKey)
        }
    }

    private func restoreSnapshot() {
        guard snapshot == nil,
              let data = UserDefaults.standard.data(forKey: Self.snapshotKey),
              let stored = try? JSONDecoder().decode(BadgeSnapshot.self, from: data),
              stored.uid == Auth.auth().currentUser?.uid else { return }
        snapshot = stored
        if progressByID.isEmpty {
            progressByID = Dictionary(stored.progress.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// Au premier passage de la session, on n'appelle que si la galerie a bougé
    /// depuis la dernière réponse. Ensuite, seulement si un badge encore fermé
    /// a pu tomber.
    private func needsEvaluation(_ facts: BadgeFacts, isFirstCheck: Bool) -> Bool {
        guard let snapshot else { return true }
        if isFirstCheck { return snapshot.galleryCount != facts.films.count }

        let added = max(0, facts.films.count - snapshot.galleryCount)
        if added >= Self.maxFilmsBetweenChecks { return true }

        let tally = BadgeTally(films: facts.films)
        return snapshot.progress.contains { badge in
            guard !badge.unlocked else { return false }
            switch badge.id {
            case "sorter":
                return badge.current + Self.decisions - snapshot.decisions >= badge.target
            case "clean_list":
                guard let count = facts.watchlistCount else { return false }
                // Le record d'abord : le serveur ne le retient qu'en évaluant.
                return snapshot.watchlistPeak >= Self.watchlistPeakTarget
                    ? count == 0
                    : count >= Self.watchlistPeakTarget
            default:
                // Un badge que l'app ne sait pas compter : au pire, un cran par
                // film ajouté.
                return (tally[badge.id] ?? badge.current + added) >= badge.target
            }
        }
    }

    /// À appeler chaque fois que la taille de la galerie change, quelle que
    /// soit la cause (swipe, fiche film, CinéMatch…) — la galerie est le seul
    /// signal commun à tous les chemins qui peuvent décrocher un badge ou
    /// faire monter d'une distinction.
    func checkForNewAchievements(_ facts: BadgeFacts) async {
        guard !isChecking else {
            recheckFacts = facts
            return
        }
        isChecking = true
        await runCheck(facts)
        while let next = recheckFacts {
            recheckFacts = nil
            await runCheck(next)
        }
        isChecking = false
    }

    private func runCheck(_ facts: BadgeFacts) async {
        restoreSnapshot()
        let galleryCount = facts.films.count
        let isFirstCheck = !hasEstablishedBaseline
        let previousDistinction = lastKnownGalleryCount.map(Distinction.distinction(for:))

        let refreshed: Bool
        if needsEvaluation(facts, isFirstCheck: isFirstCheck) {
            refreshed = await refresh(facts)
        } else {
            // Rien n'a pu tomber : la dernière réponse vaut toujours, et sert
            // de référence à la session.
            refreshed = false
            hasEstablishedBaseline = true
        }
        lastKnownGalleryCount = galleryCount

        // La distinction se lit sur la galerie, qui est sur le téléphone : elle
        // se fête même quand le serveur des badges n'a pas répondu.
        let newDistinction = Distinction.distinction(for: galleryCount)
        let promotion = previousDistinction.flatMap {
            newDistinction.rawValue > $0.rawValue ? Celebration.distinction(newDistinction) : nil
        }

        // Une lecture ratée ne pose pas de référence. Posée sur un état vide
        // (démarrage hors ligne), elle faisait fêter d'affilée, au film
        // suivant, chaque badge déjà obtenu.
        if refreshed { hasEstablishedBaseline = true }

        if let promotion {
            pendingCelebrations.append(promotion)
        }
    }

    private func celebrateNew(since before: [String: BadgeProgress]) {
        for badge in BadgeCatalog.all {
            guard let now = progressByID[badge.id], now.unlocked, before[badge.id]?.unlocked != true else { continue }
            pendingCelebrations.append(.badge(badge, unlockedBy: now.unlockedBy))
        }
    }

    /// Referme la célébration en tête de file et laisse passer la suivante.
    func dismissCurrentCelebration() {
        guard !pendingCelebrations.isEmpty else { return }
        pendingCelebrations.removeFirst()
    }

    /// À appeler à la déconnexion : sans ça, la référence d'un compte reste
    /// active pour le suivant qui se connecterait dans la même session.
    func resetAchievementTracking() {
        lastKnownGalleryCount = nil
        recheckFacts = nil
        snapshot = nil
        hasEstablishedBaseline = false
        pendingCelebrations = []
        progressByID = [:]
    }
}
