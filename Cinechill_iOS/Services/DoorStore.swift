//
//  DoorStore.swift
//  Cinechill_iOS
//

import Foundation

/// L'état de la porte, tenu pour toute l'application.
///
/// Il vit à la racine et non dans l'onglet CinéMatch, pour une raison
/// précise : **un artéfact se gagne ailleurs qu'à l'endroit où il s'affiche**.
/// On balaie une carte dans Découvrir, on pose un cœur depuis la galerie, on
/// range un film dans la watchlist — et c'est à cet instant-là qu'il faut le
/// dire, pas à la prochaine visite de l'onglet.
///
/// C'est aussi lui qui décide de ce qui se fête : la porte, elle, ne fait que
/// se peindre sur ce qu'il raconte.
@Observable
@MainActor
final class DoorStore {
    /// Les artéfacts déjà fêtés, d'un lancement à l'autre. Absente, la clé veut
    /// dire « jamais mesuré » : la première réponse du serveur prend alors
    /// l'existant pour acquis sans le fêter, sinon un compte déjà riche
    /// ouvrirait sur une rafale de célébrations.
    private static let celebratedKey = "cinematch.doorCelebratedKeys"
    private static let seriesCelebratedKey = "cinematch.seriesDoorCelebratedKeys"
    /// Ce qui s'efface quand un autre compte se connecte : la Porte en cache
    /// et l'historique de ses célébrations.
    static var accountScopedKeys: [String] {
        [celebratedKey, seriesCelebratedKey] + DoorState.cacheKeys
    }

    private let client: any RecommendationFetching

    private(set) var door: DoorState
    /// Le serveur a-t-il déjà raconté cette porte ? Tant que non, on n'affiche
    /// qu'un état plausible tiré du cache, et rien ne se fête.
    private(set) var hasMeasured = false
    /// L'artéfact tout juste gagné, à célébrer puis à remettre à `nil`.
    private(set) var celebration: DoorArtifactKey?
    /// La Porte des séries : mêmes trois étapes, à l'échelle des séries.
    private(set) var seriesDoor: DoorState
    /// L'étape gagnée l'a été sur la Porte des séries.
    private(set) var celebrationIsSeries = false

    /// Ce que la planche d'une étape demande à l'onglet CinéMatch : montrer la
    /// Porte. La planche s'affiche à la racine, au-dessus de n'importe quel
    /// onglet ; c'est l'onglet CinéMatch qui sait ouvrir sa Porte, et il lit la
    /// demande dès qu'il est monté.
    enum Request: Equatable {
        case showDoor(MediaFormat)

        var format: MediaFormat {
            switch self {
            case .showDoor(let format): format
            }
        }
    }

    private(set) var request: Request?

    func post(_ request: Request) {
        self.request = request
    }

    /// L'onglet a pris la demande en charge.
    func consumeRequest() -> Request? {
        defer { request = nil }
        return request
    }

    /// La Porte dont l'étape vient d'être gagnée : c'est elle que la planche
    /// raconte, avec ses mots à elle.
    var celebrationDoor: DoorState { celebrationIsSeries ? seriesDoor : door }

    /// La Porte d'un format.
    func door(for format: MediaFormat) -> DoorState {
        format == .series ? seriesDoor : door
    }

    private var isRefreshing = false

    /// Ce que la bibliothèque dit des deux Portes en ce moment. `nil` tant que
    /// la galerie n'est pas arrivée.
    private var facts: DoorFacts?
    /// Les étapes que la galerie remplissait à la dernière mesure. `nil` : le
    /// serveur n'a encore jamais raconté cette Porte sur ce téléphone.
    private var measuredSteps: [Bool]?
    private var measuredDislikes: Int?
    private var lastMeasuredAt: Date?
    /// La dernière mesure a échoué : la suivante part sans condition.
    private var needsRetry = false

    /// Au-delà, une Porte qu'on a sous les yeux se remesure : une planche a pu
    /// être remplie sur un autre appareil.
    private static let freshness: TimeInterval = 3600

    init(client: any RecommendationFetching = BackendRecommendationClient()) {
        self.client = client
        let cached = DoorState.cached
        let cachedSeries = DoorState.cachedSeries
        self.door = cached ?? .initial
        self.seriesDoor = cachedSeries ?? .initialSeries
        if let cached, let cachedSeries {
            measuredSteps = DoorFacts.countedKeys.map { cached.artifact($0)?.done == true }
                + DoorFacts.countedKeys.map { cachedSeries.artifact($0)?.done == true }
        }
    }

    /// La bibliothèque est arrivée, ou vient de bouger.
    ///
    /// Les films, les genres et les cœurs se comptent sur le téléphone, qui
    /// tient la même galerie que le serveur. Celui-ci n'est appelé que
    /// lorsqu'une étape change d'état : il relit toute la galerie pour répondre,
    /// et le faisait à chaque film rangé, Porte ouverte depuis longtemps ou non.
    ///
    /// Le premier passage de la session se fait en silence : ce qui s'est gagné
    /// pendant que l'app était fermée est un dû, pas un exploit.
    func libraryChanged(_ gallery: [GalleryEntry]) async {
        let fresh = DoorFacts(gallery)
        let isFirst = facts == nil
        facts = fresh
        show(fresh)
        guard needsMeasure(fresh) else {
            if measuredDislikes == nil { measuredDislikes = fresh.dislikes }
            return
        }
        await measure(announcing: !isFirst)
    }

    /// Remesure la porte. Ne lève jamais : une porte qu'on n'a pas pu remesurer
    /// reste celle qu'on connaissait, ce qui vaut mieux qu'un écran vide.
    ///
    /// À appeler quand le serveur vient d'apprendre ce que la galerie ne dit
    /// pas : une page de déceptions.
    func refresh() async {
        // Rien ne s'annonce tant que la bibliothèque n'est pas là.
        guard facts != nil else { return }
        await measure(announcing: true)
    }

    /// La Porte est à l'écran : une mesure par heure au plus.
    func refreshIfStale() async {
        if let lastMeasuredAt, !needsRetry, Date.now.timeIntervalSince(lastMeasuredAt) < Self.freshness { return }
        await refresh()
    }

    private func needsMeasure(_ facts: DoorFacts) -> Bool {
        guard let measuredSteps, !needsRetry else { return true }
        if steps(facts) != measuredSteps { return true }
        // Un « Pas aimé » compte comme un film passé en revue, et seul le
        // serveur tient ce compte-là.
        guard door.artifact(.deceptions)?.done != true, let measuredDislikes else { return false }
        return facts.dislikes != measuredDislikes
    }

    private func steps(_ facts: DoorFacts) -> [Bool] {
        func reached(_ counts: [DoorArtifactKey: Int], _ state: DoorState) -> [Bool] {
            DoorFacts.countedKeys.map { key in
                (counts[key] ?? 0) >= (state.artifact(key)?.target ?? .max)
            }
        }
        return reached(facts.films, door) + reached(facts.series, seriesDoor)
    }

    private func show(_ facts: DoorFacts) {
        let films = door.counting(facts.films)
        if films != door { door = films }
        let series = seriesDoor.counting(facts.series)
        if series != seriesDoor { seriesDoor = series }
    }

    /// Une mesure demandée pendant qu'une autre tourne : elle repart à la fin,
    /// sans quoi la planche qui vient d'allumer une étape attendait le
    /// balayage suivant pour la voir comptée et fêtée.
    private var remeasure = false

    private func measure(announcing: Bool) async {
        guard !isRefreshing else {
            remeasure = true
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            if remeasure {
                remeasure = false
                Task { await measure(announcing: announcing) }
            }
        }

        // Ce que la galerie disait au départ de la demande : si elle bouge
        // pendant l'attente, la comparaison suivante le verra.
        let asked = facts
        guard let reading = try? await client.fetchDoors(),
              let fresh = reading.door else {
            needsRetry = true
            return
        }
        needsRetry = false
        lastMeasuredAt = .now
        door = fresh
        DoorState.cache(fresh)
        if let freshSeries = reading.seriesDoor {
            seriesDoor = freshSeries
            DoorState.cache(freshSeries)
        }
        hasMeasured = true
        if let asked {
            // Sur les seuils que le serveur vient de donner.
            measuredSteps = steps(asked)
            measuredDislikes = asked.dislikes
        }

        guard announcing else {
            sealBaseline()
            return
        }
        pickCelebration()
    }

    /// Prend l'état courant pour acquis, sans rien fêter. C'est le point de
    /// départ à partir duquel un gain devient un gain.
    private func sealBaseline() {
        for (state, key) in [(door, Self.celebratedKey), (seriesDoor, Self.seriesCelebratedKey)] {
            let lit = state.artifacts.filter(\.done).compactMap(\.artifactKey)
            UserDefaults.standard.set(lit.map(\.rawValue).joined(separator: ","), forKey: key)
        }
    }

    /// La célébration vue, on passe à la suivante s'il y en a une : deux
    /// artéfacts gagnés d'un coup se fêtent l'un après l'autre, jamais
    /// ensemble.
    func dismissCelebration() {
        celebration = nil
        // Deux artéfacts gagnés du même geste s'annoncent l'un après l'autre,
        // avec un temps entre les deux : enchaînés dans la même image, ils se
        // lisent comme un clignotement plutôt que comme deux gains.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            self?.pickCelebration()
        }
    }

    /// Le premier artéfact allumé qu'on n'a pas encore fêté. Ceux des films
    /// d'abord, ceux des séries ensuite : deux gains du même geste s'annoncent
    /// l'un après l'autre, comme sur une seule Porte.
    private func pickCelebration() {
        guard celebration == nil else { return }
        if let key = freshlyLit(in: door, storedUnder: Self.celebratedKey) {
            celebrationIsSeries = false
            celebration = key
        } else if let key = freshlyLit(in: seriesDoor, storedUnder: Self.seriesCelebratedKey) {
            celebrationIsSeries = true
            celebration = key
        }
    }

    private func freshlyLit(in state: DoorState, storedUnder storageKey: String) -> DoorArtifactKey? {
        let lit = state.artifacts.filter(\.done).compactMap(\.artifactKey)
        let defaults = UserDefaults.standard

        guard let stored = defaults.string(forKey: storageKey) else {
            defaults.set(lit.map(\.rawValue).joined(separator: ","), forKey: storageKey)
            return nil
        }

        var seen = Set(stored.split(separator: ",").map(String.init))
        guard let fresh = lit.first(where: { !seen.contains($0.rawValue) }) else { return nil }
        seen.insert(fresh.rawValue)
        defaults.set(seen.sorted().joined(separator: ","), forKey: storageKey)
        return fresh
    }
}

/// Ce que la galerie dit des étapes qu'elle suffit à compter. Les mêmes comptes
/// que `doorStateFrom` et `seriesDoorStateFrom`, côté serveur.
private struct DoorFacts {
    static let countedKeys: [DoorArtifactKey] = [.memoire, .eventail, .coeur]

    let films: [DoorArtifactKey: Int]
    let series: [DoorArtifactKey: Int]
    let dislikes: Int

    init(_ gallery: [GalleryEntry]) {
        let movies = gallery.filter { $0.mediaType == .movie }
        let seasons = gallery.filter { $0.mediaType == .tv }
        films = [
            .memoire: movies.count,
            .eventail: Set(movies.flatMap(\.genreIds)).count,
            .coeur: movies.count(where: \.isLoved),
        ]
        series = [
            // Des séries, pas des saisons.
            .memoire: Set(seasons.map(\.tmdbId)).count,
            .eventail: Set(seasons.flatMap(\.genreIds)).count,
            .coeur: seasons.count(where: \.isLoved),
        ]
        dislikes = movies.count(where: \.isDisliked)
    }
}
