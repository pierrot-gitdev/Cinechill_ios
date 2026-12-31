//
//  HallOfFameStore.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth
import Observation

/// Mon hall of fame : les acteurs et les réalisateurs dont on a vu la moitié
/// des films, et ceux qui vont y entrer.
///
/// Partagé, comme `LanguageStore` : on coche « Vu » depuis le deck, la
/// recherche ou une fiche ouverte trois feuilles plus bas, et les écrans qui
/// montrent le hall doivent dire la même chose.
///
/// Personne ne s'ajoute à la main. Le magasin tient la liste des films qui
/// comptent ; la galerie, que l'app écoute en direct, dit lesquels sont vus
/// (`ArtistProgress`). Quand un film fait passer un artiste au seuil, le
/// serveur refait le compte et lui donne sa place : c'est lui qui tranche.
@Observable
@MainActor
final class HallOfFameStore {
    static let shared = HallOfFameStore()

    enum Phase { case idle, loading, loaded, failed }

    /// Dans l'ordre d'entrée.
    private(set) var entries: [HallEntry] = []
    private(set) var near: [NearArtist] = []
    private(set) var hidden: Set<Int> = []
    private(set) var phase: Phase = .idle
    /// Le serveur compte encore. La première fois, des centaines de films sont
    /// à lire : il rend ce qu'il a trouvé toutes les quatre secondes.
    private(set) var isFilling = false
    /// Les retraits et les retours en cours d'écriture, artiste par artiste.
    private(set) var inFlight: Set<Int> = []
    /// Une écriture refusée, dite là où l'on a touché.
    private(set) var failure: String?
    /// Les artistes qui viennent d'entrer, le temps de l'écran qui le fête.
    private(set) var celebration: HallCelebration?
    /// Les titres des artistes croisés ailleurs : la page ouverte, la
    /// recherche.
    private(set) var counts: [Int: [CountedTitle]] = [:]

    private let client = ArtistClient()
    private var authHandle: AuthStateDidChangeListenerHandle?
    private var uid: String?
    private var loadedAt: Date?
    /// La galerie au dernier compte, pour savoir dans quel sens elle a bougé.
    private var library: Set<String> = []
    /// Elle a bougé depuis la dernière lecture : des artistes inconnus ici ont
    /// pu s'approcher.
    private var isStale = false
    /// La dernière réponse n'était pas complète, et personne n'a demandé la
    /// suite (écran quitté, panne).
    private var isIncomplete = false
    /// Ceux dont le serveur doit refaire le compte.
    private var toCheck: Set<Int> = []
    private var checkTask: Task<Void, Never>?
    private var countsInFlight: Set<Int> = []
    private var loadTask: Task<Void, Never>?
    /// La lecture en cours : celle d'un autre compte ne referme pas la suivante.
    private var loadTicket: UUID?
    /// À qui appartient chaque titre, pour la carte de Découvrir et la fiche,
    /// qui le demandent à chaque rendu.
    private var memberByTitle: [String: Int] = [:]
    private var nearByTitle: [String: [Int]] = [:]

    /// Une date de sortie peut changer dans la journée, pas dans la minute.
    private static let freshness: TimeInterval = 3600
    /// La galerie a bougé : on relit plus tôt, sans le faire à chaque film.
    private static let staleFreshness: TimeInterval = 60
    /// Au lancement, si la galerie a bougé depuis la veille.
    private static let launchFreshness: TimeInterval = 24 * 3600
    /// Un compte avance à chaque demande ; cette borne n'arrête qu'un serveur
    /// qui ne finirait jamais.
    private static let maxPasses = 20

    /// La dernière réponse du serveur, gardée une semaine et par compte. Elle
    /// suffit à tout ce qui n'est pas le hall lui-même : marquer une carte de
    /// Découvrir, voir venir une entrée. Une place gagnée, perdue ou masquée
    /// l'efface.
    private let cache = DiskCache(name: "hall_of_fame_2", defaultTTL: 7 * 24 * 3600)

    private func cacheKey(_ uid: String) -> String { "\(uid)|\(AppLanguage.current.tmdbTag)" }
    private func galleryCountKey(_ uid: String) -> String { "hallOfFame.galleryCount.\(uid)" }

    private func forgetCache() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let key = cacheKey(uid)
        Task { await cache.remove(for: key) }
    }

    private init() {}

    func start() {
        guard authHandle == nil else { return }
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let uid = user?.uid
            Task { @MainActor [weak self] in
                guard let self, self.uid != uid else { return }
                self.reset()
                self.uid = uid
            }
        }
    }

    private func reset() {
        checkTask?.cancel()
        checkTask = nil
        loadTask?.cancel()
        loadTask = nil
        toCheck = []
        entries = []
        near = []
        hidden = []
        counts = [:]
        countsInFlight = []
        phase = .idle
        inFlight = []
        failure = nil
        celebration = nil
        loadedAt = nil
        library = []
        isStale = false
        isIncomplete = false
        isFilling = false
        memberByTitle = [:]
        nearByTitle = [:]
    }

    // MARK: - Lecture

    func contains(_ id: Int) -> Bool { entries.contains { $0.id == id } }

    func entry(_ id: Int) -> HallEntry? { entries.first { $0.id == id } }

    private static func key(_ item: MediaItem) -> String { "\(item.mediaType.rawValue)-\(item.tmdbId)" }

    /// L'artiste du hall à qui ce titre appartient, le réalisateur d'abord.
    func entry(for item: MediaItem) -> HallEntry? {
        memberByTitle[Self.key(item)].flatMap(entry)
    }

    /// L'artiste que ce titre rapproche le plus de son entrée.
    func nearest(for item: MediaItem, in library: Set<String>) -> (artist: HallArtist, progress: ArtistProgress)? {
        (nearByTitle[Self.key(item)] ?? [])
            .compactMap { id in near.first { $0.id == id } }
            .map { (artist: $0.artist, progress: ArtistProgress($0.titles, in: library)) }
            .filter { $0.progress.isNear && !hidden.contains($0.artist.id) && !contains($0.artist.id) }
            .min { $0.progress.remaining < $1.progress.remaining }
    }

    /// Les titres qui comptent pour un artiste, d'où qu'on les tienne.
    func titles(of id: Int) -> [CountedTitle]? {
        entry(id)?.titles ?? near.first { $0.id == id }?.titles ?? counts[id]
    }

    /// Le hall, un film à voir en tête, puis les derniers entrés.
    func ranked(in library: Set<String>) -> [HallEntry] {
        let latest = Array(entries.reversed())
        return latest.filter { $0.unseenRelease(in: library) != nil }
            + latest.filter { $0.unseenRelease(in: library) == nil }
    }

    /// Ceux à qui il manque trois films au plus, le plus près d'entrer
    /// d'abord. Compté sur la galerie du moment.
    func soon(in library: Set<String>) -> [NearArtist] {
        near
            .filter { !hidden.contains($0.id) && !contains($0.id) }
            .map { (person: $0, progress: ArtistProgress($0.titles, in: library)) }
            .filter(\.progress.isNear)
            .enumerated()
            .sorted { lhs, rhs in
                let (a, b) = (lhs.element.progress, rhs.element.progress)
                if a.remaining != b.remaining { return a.remaining < b.remaining }
                if a.seen != b.seen { return a.seen > b.seen }
                return lhs.offset < rhs.offset
            }
            .map(\.element.person)
    }

    // MARK: - Chargement

    /// Au lancement, sans que personne ne regarde le hall : le disque d'abord.
    /// Le serveur s'il n'y a rien, ou si la galerie a bougé depuis la veille.
    func prepare(_ store: LibraryStore) async {
        guard phase != .loaded else { return }
        await restore(store)
        guard phase == .loaded, let owner = uid, let loadedAt else {
            await load(store)
            return
        }
        let counted = UserDefaults.standard.integer(forKey: galleryCountKey(owner))
        if counted != store.galleryIDs.count, Date.now.timeIntervalSince(loadedAt) > Self.launchFreshness {
            await load(store)
        }
    }

    private func restore(_ store: LibraryStore) async {
        #if DEBUG
        if DebugFixtures.hall != nil { return }
        #endif
        guard phase == .idle || phase == .failed, store.hasLoadedGalleryOnce,
              let owner = Auth.auth().currentUser?.uid,
              let kept = await cache.read(for: cacheKey(owner)), !kept.isExpired,
              let found = try? client.hall(from: kept.data),
              phase == .idle || phase == .failed,
              Auth.auth().currentUser?.uid == owner else { return }
        adopt(found, library: store.galleryIDs)
        loadedAt = kept.storedAt
    }

    /// Le hall est à l'écran : ses sorties doivent être du jour.
    func loadIfNeeded(_ store: LibraryStore) async {
        if phase != .loaded { await restore(store) }
        if phase == .loaded, !isIncomplete, let loadedAt,
           Date.now.timeIntervalSince(loadedAt) < (isStale ? Self.staleFreshness : Self.freshness) { return }
        await load(store)
    }

    /// Attend la galerie : comptés sur une galerie encore vide, tous les
    /// artistes paraîtraient loin, et leur place perdue.
    ///
    /// Une réponse incomplète s'affiche tout de suite, et la suite est demandée
    /// derrière : le hall se remplit au lieu de se faire attendre.
    ///
    /// Le magasin tient la lecture, les écrans l'attendent : lancée par le
    /// profil, elle s'arrêtait quand on ouvrait « Tout voir ».
    func load(_ store: LibraryStore) async {
        if loadTask == nil {
            let ticket = UUID()
            loadTicket = ticket
            loadTask = Task {
                await read(store)
                if loadTicket == ticket { loadTask = nil }
            }
        }
        await loadTask?.value
    }

    private func read(_ store: LibraryStore) async {
        guard store.hasLoadedGalleryOnce,
              let owner = Auth.auth().currentUser?.uid else { return }
        func isSameOwner() -> Bool { Auth.auth().currentUser?.uid == owner }
        var hasAnswer = phase == .loaded
        phase = .loading
        defer { if isSameOwner() { isFilling = false } }
        do {
            for _ in 0 ..< Self.maxPasses {
                isStale = false
                let (found, data) = try await fetch()
                guard isSameOwner() else { return }
                // Une copie incomplète ferait croire au prochain lancement que
                // le compte est fini.
                if let data, !found.isPartial { await cache.store(data, for: cacheKey(owner)) }
                guard isSameOwner() else { return }
                UserDefaults.standard.set(store.galleryIDs.count, forKey: galleryCountKey(owner))
                isFilling = found.isPartial
                adopt(found, library: store.galleryIDs)
                loadedAt = .now
                hasAnswer = true
                if !found.isPartial { return }
            }
        } catch {
            guard isSameOwner() else { return }
            // Un rechargement raté garde ce qui est à l'écran. Un compte arrêté
            // avant son premier artiste n'a rien à garder.
            let hasNothing = isIncomplete && entries.isEmpty && near.isEmpty
            phase = hasAnswer && !hasNothing ? .loaded : .failed
            isStale = hasAnswer
        }
    }

    private func fetch() async throws -> (HallSnapshot, Data?) {
        #if DEBUG
        if let fixture = DebugFixtures.hall { return (fixture, nil) }
        #endif
        let answer = try await client.hall()
        return (answer.snapshot, answer.data)
    }

    private func adopt(_ found: HallSnapshot, library: Set<String>) {
        entries = found.entries
        near = found.near
        hidden = found.hidden
        isStale = found.isPartial
        isIncomplete = found.isPartial
        phase = .loaded
        self.library = library
        indexChanged()
        celebrateNewcomers()
        // Un film coché pendant la lecture, ou sur un autre appareil depuis la
        // copie gardée : le serveur ne l'avait pas compté.
        requestCheck(Set(near.filter {
            !contains($0.id) && !hidden.contains($0.id) && ArtistProgress($0.titles, in: library).hasEarnedEntry
        }.map(\.id)))
    }

    /// Les titres de quelques artistes trouvés par la recherche. Un échec ne
    /// se dit pas : la ligne garde le nom et le métier.
    func loadCounts(_ ids: [Int]) async {
        let wanted = ids.filter { titles(of: $0) == nil && !countsInFlight.contains($0) }
        guard !wanted.isEmpty else { return }
        let owner = uid
        countsInFlight.formUnion(wanted)
        defer { countsInFlight.subtract(wanted) }
        guard let found = try? await client.counts(wanted), uid == owner else { return }
        counts.merge(found) { _, new in new }
    }

    func isCounting(_ id: Int) -> Bool { countsInFlight.contains(id) }

    /// La page d'un artiste vient de s'ouvrir : ses films comptent dès
    /// maintenant, même s'il était loin. Un artiste déjà au seuil sans place
    /// (croisé dans de petits rôles) la demande.
    func watch(_ page: ArtistPage, library: Set<String>) {
        let id = page.artist.id
        counts[id] = page.counted
        guard phase == .loaded, !contains(id), !hidden.contains(id),
              ArtistProgress(page.counted, in: library).hasEarnedEntry else { return }
        requestCheck([id])
    }

    // MARK: - La galerie bouge

    /// À appeler quand la galerie change. Ne demande le serveur que pour les
    /// artistes que ce changement fait entrer ou sortir.
    func galleryChanged(_ now: Set<String>) {
        guard phase == .loaded || phase == .loading, now != library else { return }
        let before = library
        library = now
        isStale = true

        var concerned: Set<Int> = []
        for entry in entries {
            let count = ArtistProgress(entry.titles, in: now)
            // Une place gagnée se garde quand un film sort ; elle se perd quand
            // on retire soi-même un film.
            if !count.hasEarnedEntry, count.seen < ArtistProgress(entry.titles, in: before).seen {
                concerned.insert(entry.id)
            }
        }
        let others = near.map { ($0.id, $0.titles) } + counts.map { ($0.key, $0.value) }
        for (id, titles) in others where !contains(id) && !hidden.contains(id) {
            if ArtistProgress(titles, in: now).hasEarnedEntry,
               !ArtistProgress(titles, in: before).hasEarnedEntry {
                concerned.insert(id)
            }
        }
        requestCheck(concerned)
    }

    /// Dix films cochés d'affilée font une demande, pas dix.
    private func requestCheck(_ ids: Set<Int>) {
        #if DEBUG
        if DebugFixtures.hall != nil { return }
        #endif
        toCheck.formUnion(ids)
        guard !toCheck.isEmpty, checkTask == nil else { return }
        let owner = uid
        checkTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            while !Task.isCancelled, uid == owner, !toCheck.isEmpty {
                let batch = Array(toCheck.prefix(20))
                toCheck.subtract(batch)
                // Un échec ne se dit pas : le prochain chargement refait tout.
                guard let answer = try? await client.check(batch), !Task.isCancelled, uid == owner else { continue }
                apply(answer)
            }
            if !Task.isCancelled { checkTask = nil }
        }
    }

    private func apply(_ answer: (entries: [HallEntry], out: Set<Int>)) {
        // Sorti, il redevient quelqu'un à qui il manque un film.
        let leaving = entries.filter { answer.out.contains($0.id) }
        entries.removeAll { answer.out.contains($0.id) }
        near += leaving.filter { left in !near.contains { $0.id == left.id } }
            .map { NearArtist(artist: $0.artist, titles: $0.titles) }
        for entry in answer.entries {
            if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                entries[index] = entry
            } else {
                entries.append(entry)
            }
        }
        if !answer.entries.isEmpty || !leaving.isEmpty { forgetCache() }
        indexChanged()
        celebrateNewcomers()
    }

    // MARK: - Retirer, remettre

    /// Rien ne change à l'écran avant la réponse du serveur : le faisceau
    /// tourne dans le bouton touché.
    func hide(_ id: Int) {
        write(id) { [client] in
            try await client.hide(id)
        } then: { store, _ in
            if let gone = store.entry(id) { store.counts[id] = gone.titles }
            store.entries.removeAll { $0.id == id }
            store.hidden.insert(id)
        }
    }

    func show(_ id: Int) {
        write(id) { [client] in
            try await client.show(id)
        } then: { store, entry in
            store.hidden.remove(id)
            if !store.contains(id) { store.entries.append(entry) }
        }
    }

    private func write<Answer: Sendable>(
        _ id: Int, _ send: @escaping () async throws -> Answer,
        then change: @escaping (HallOfFameStore, Answer) -> Void
    ) {
        guard !inFlight.contains(id) else { return }
        let owner = uid
        inFlight.insert(id)
        failure = nil
        Task {
            defer { inFlight.remove(id) }
            do {
                let answer = try await send()
                guard uid == owner else { return }
                change(self, answer)
                forgetCache()
                indexChanged()
            } catch {
                guard uid == owner, !(error is CancellationError) else { return }
                Haptics.warning()
                failure = (error as? LocalizedError)?.errorDescription ?? ArtistClientError.unavailable.errorDescription
            }
        }
    }

    func acknowledgeFailure() { failure = nil }

    // MARK: - Les entrées

    /// Un seul écran pour tous ceux qui entrent ensemble. Les suivants
    /// attendent qu'il se ferme. Tant que le compte n'est pas fini, d'autres
    /// peuvent arriver : on les fête ensemble, à la fin.
    private func celebrateNewcomers() {
        guard celebration == nil, !isIncomplete else { return }
        let newcomers = entries.filter(\.isNew)
        if !newcomers.isEmpty { celebration = HallCelebration(entries: newcomers) }
    }

    func dismissCelebration() {
        guard let shown = celebration else { return }
        for index in entries.indices where shown.id.contains(entries[index].id) { entries[index].isNew = false }
        celebration = nil
        forgetCache()
        Task {
            // Un échec la refera voir au prochain chargement.
            for start in stride(from: 0, to: shown.id.count, by: 20) {
                try? await client.markCelebrated(Array(shown.id[start...].prefix(20)))
            }
            // On prévient de leurs sorties : sans réponse encore donnée à iOS,
            // l'autorisation provisoire suffit.
            _ = await NotificationPermission.shared.ensureDeliverable()
        }
        celebrateNewcomers()
    }

    private func indexChanged() {
        var members: [String: Int] = [:]
        // Les réalisateurs d'abord, puis dans l'ordre d'arrivée.
        for role in [ArtistRole.director, .actor] {
            for entry in entries where entry.artist.role == role {
                for title in entry.titles {
                    let key = "\(title.mediaType.rawValue)-\(title.tmdbId)"
                    if members[key] == nil { members[key] = entry.id }
                }
                for release in entry.releases where members[release.item.id] == nil {
                    members[release.item.id] = entry.id
                }
            }
        }
        memberByTitle = members
        nearByTitle = near.reduce(into: [:]) { index, person in
            for title in person.titles {
                index["\(title.mediaType.rawValue)-\(title.tmdbId)", default: []].append(person.id)
            }
        }
    }
}
