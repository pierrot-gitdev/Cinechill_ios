//
//  HallOfFameStore.swift
//  Cinechill_iOS
//

import Foundation
import FirebaseAuth
import Observation

/// Mon hall of fame : les acteurs et les réalisateurs choisis, et ce qui leur
/// arrive.
///
/// Partagé, comme `LanguageStore` : on ajoute quelqu'un depuis le profil, la
/// recherche ou une fiche ouverte trois feuilles plus bas, et les cinq écrans
/// qui le montrent doivent dire la même chose.
///
/// Le magasin ne compte rien lui-même. Il tient la liste des films qui
/// comptent ; la galerie, que l'app écoute en direct, dit lesquels sont vus
/// (`ArtistProgress`). La barre avance donc dès que le film entre en galerie.
@Observable
@MainActor
final class HallOfFameStore {
    static let shared = HallOfFameStore()

    enum Phase { case idle, loading, loaded, failed }

    private(set) var entries: [HallEntry] = []
    private(set) var phase: Phase = .idle
    private(set) var suggestions: [ArtistSuggestion] = []
    private(set) var suggestionsPhase: Phase = .idle
    /// Les ajouts et les retraits en cours d'écriture, artiste par artiste.
    private(set) var inFlight: Set<Int> = []
    /// Le dernier entré, le temps du mot qui l'annonce.
    private(set) var lastAdded: HallArtist?
    /// Une écriture refusée, dite là où l'on a touché.
    private(set) var failure: String?
    /// L'artiste dont tous les films viennent d'être vus.
    private(set) var celebration: HallEntry?

    private let client = ArtistClient()
    private var authHandle: AuthStateDidChangeListenerHandle?
    private var uid: String?
    private var loadedAt: Date?
    /// Ceux dont il manquait un film au dernier compte. Seuls ceux-là se
    /// fêtent : ce qui était déjà acquis au chargement ne s'annonce pas.
    private var unfinished: Set<Int> = []
    /// À qui appartient chaque titre du hall, pour la carte de
    /// Découvrir et la fiche, qui le demandent à chaque rendu.
    private var artistByEntryID: [String: Int] = [:]

    /// Une date de sortie peut changer dans la journée, pas dans la minute.
    private static let freshness: TimeInterval = 3600

    /// La dernière réponse du serveur, gardée une semaine et par compte. Elle
    /// suffit à tout ce qui n'est pas le hall lui-même : marquer une carte de
    /// Découvrir, fêter le dernier film d'un artiste. Un ajout, un retrait ou un
    /// cadre gagné l'efface.
    private let cache = DiskCache(name: "hall_of_fame", defaultTTL: 7 * 24 * 3600)

    private func cacheKey(_ uid: String) -> String { "\(uid)|\(AppLanguage.current.tmdbTag)" }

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
        entries = []
        phase = .idle
        suggestions = []
        suggestionsPhase = .idle
        inFlight = []
        lastAdded = nil
        failure = nil
        celebration = nil
        loadedAt = nil
        unfinished = []
        artistByEntryID = [:]
    }

    // MARK: - Lecture

    func contains(_ id: Int) -> Bool { entries.contains { $0.id == id } }

    func entry(_ id: Int) -> HallEntry? { entries.first { $0.id == id } }

    /// L'artiste du hall à qui ce titre appartient, le réalisateur d'abord.
    func entry(for item: MediaItem) -> HallEntry? {
        let key = "\(item.mediaType.rawValue)-\(item.tmdbId)"
        return artistByEntryID[key].flatMap(entry)
    }

    /// Le hall du plus avancé au moins avancé, un film à voir en tête.
    func ranked(in library: Set<String>) -> [HallEntry] {
        entries
            .map { (entry: $0, isNew: $0.unseenRelease(in: library) != nil, part: ArtistProgress($0.titles, in: library).fraction) }
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.isNew != rhs.element.isNew { return lhs.element.isNew }
                if lhs.element.part != rhs.element.part { return lhs.element.part > rhs.element.part }
                return lhs.offset < rhs.offset
            }
            .map(\.element.entry)
    }

    // MARK: - Chargement

    /// Au lancement, sans que personne ne regarde le hall : le disque d'abord,
    /// le serveur seulement s'il n'y a rien.
    func prepare(_ library: LibraryStore) async {
        guard phase != .loaded else { return }
        await restore(library)
        if phase != .loaded { await load(library) }
    }

    private func restore(_ library: LibraryStore) async {
        #if DEBUG
        if DebugFixtures.hall != nil { return }
        #endif
        guard phase == .idle || phase == .failed, library.hasLoadedGalleryOnce,
              let owner = Auth.auth().currentUser?.uid,
              let kept = await cache.read(for: cacheKey(owner)), !kept.isExpired,
              let found = try? client.hall(from: kept.data),
              phase == .idle || phase == .failed,
              Auth.auth().currentUser?.uid == owner else { return }
        entries = found
        loadedAt = kept.storedAt
        phase = .loaded
        indexChanged()
        settleFinished(library: library.galleryIDs)
    }

    /// Le hall est à l'écran : ses sorties doivent être du jour.
    func loadIfNeeded(_ library: LibraryStore) async {
        if phase != .loaded { await restore(library) }
        if phase == .loaded, let loadedAt, Date.now.timeIntervalSince(loadedAt) < Self.freshness { return }
        await load(library)
    }

    /// Attend la galerie : comptés sur une galerie encore vide, tous les
    /// artistes paraîtraient à finir, et se fêteraient à son arrivée.
    func load(_ library: LibraryStore) async {
        guard phase != .loading, library.hasLoadedGalleryOnce else { return }
        let owner = Auth.auth().currentUser?.uid
        guard owner != nil else { return }
        let wasLoaded = phase == .loaded
        phase = .loading
        do {
            #if DEBUG
            let (found, data) = if let fixture = DebugFixtures.hall { (fixture, Data?.none) } else { try await loadFromServer() }
            #else
            let (found, data) = try await loadFromServer()
            #endif
            guard let owner, Auth.auth().currentUser?.uid == owner else { return }
            if let data { await cache.store(data, for: cacheKey(owner)) }
            entries = found
            loadedAt = .now
            phase = .loaded
            indexChanged()
            settleFinished(library: library.galleryIDs)
        } catch {
            // Un rechargement raté garde ce qui est à l'écran.
            phase = wasLoaded ? .loaded : .failed
        }
    }

    private func loadFromServer() async throws -> ([HallEntry], Data?) {
        let answer = try await client.hall()
        return (answer.entries, answer.data)
    }

    func loadSuggestions() async {
        guard suggestionsPhase == .idle || suggestionsPhase == .failed else { return }
        let owner = Auth.auth().currentUser?.uid
        suggestionsPhase = .loading
        do {
            #if DEBUG
            let found = if let fixture = DebugFixtures.artistSuggestions { fixture } else { try await client.suggestions() }
            #else
            let found = try await client.suggestions()
            #endif
            guard Auth.auth().currentUser?.uid == owner else { return }
            suggestions = found
            suggestionsPhase = .loaded
        } catch {
            suggestionsPhase = .failed
        }
    }

    /// Retire des propositions ceux qui sont entrés depuis. Appelé à l'arrivée
    /// sur un écran, jamais à l'ajout : la ligne ne part pas sous le doigt.
    func pruneSuggestions() {
        suggestions.removeAll { contains($0.id) }
    }

    // MARK: - Écriture

    /// Rien ne change à l'écran avant la réponse du serveur : le faisceau
    /// tourne dans le bouton touché.
    func add(_ artist: HallArtist, library: LibraryStore) {
        guard !contains(artist.id), !inFlight.contains(artist.id) else { return }
        let owner = uid
        inFlight.insert(artist.id)
        failure = nil
        Task {
            defer { inFlight.remove(artist.id) }
            do {
                let entry = try await client.add(artist.id)
                guard uid == owner, !contains(entry.id) else { return }
                entries.append(entry)
                forgetCache()
                indexChanged()
                settleFinished(library: library.galleryIDs)
                lastAdded = entry.artist
                Haptics.success()
                // Le mot d'accueil promet une notification : sans réponse
                // encore donnée à iOS, l'autorisation provisoire suffit.
                _ = await NotificationPermission.shared.ensureDeliverable()
            } catch {
                guard uid == owner else { return }
                fail(error)
            }
        }
    }

    func remove(_ id: Int) {
        guard contains(id), !inFlight.contains(id) else { return }
        let owner = uid
        inFlight.insert(id)
        failure = nil
        Task {
            defer { inFlight.remove(id) }
            do {
                try await client.remove(id)
                guard uid == owner else { return }
                entries.removeAll { $0.id == id }
                forgetCache()
                unfinished.remove(id)
                indexChanged()
            } catch {
                guard uid == owner else { return }
                fail(error)
            }
        }
    }

    private func fail(_ error: any Error) {
        guard !(error is CancellationError) else { return }
        Haptics.warning()
        failure = (error as? LocalizedError)?.errorDescription ?? ArtistClientError.unavailable.errorDescription
    }

    func acknowledgeAdded(_ id: Int) {
        if lastAdded?.id == id { lastAdded = nil }
    }

    func acknowledgeFailure() { failure = nil }

    // MARK: - Tous ses films vus

    /// À appeler quand la galerie bouge. Fête le premier artiste dont le
    /// dernier film vient d'entrer ; les autres attendent la fermeture.
    func galleryChanged(_ library: Set<String>) {
        guard phase == .loaded, celebration == nil else { return }
        // Un film retiré remet l'artiste parmi ceux qu'il reste à finir.
        for entry in entries where !entry.hasGoldFrame && !ArtistProgress(entry.titles, in: library).isComplete {
            unfinished.insert(entry.id)
        }
        guard let index = entries.firstIndex(where: { entry in
            unfinished.contains(entry.id) && ArtistProgress(entry.titles, in: library).isComplete
        }) else { return }
        unfinished.remove(entries[index].id)
        entries[index].hasGoldFrame = true
        celebration = entries[index]
        confirmFrame(entries[index].id)
    }

    func dismissCelebration(library: Set<String>) {
        celebration = nil
        galleryChanged(library)
    }

    /// Ce qui est complet au chargement a son cadre, sans annonce.
    private func settleFinished(library: Set<String>) {
        for index in entries.indices where !entries[index].hasGoldFrame {
            if ArtistProgress(entries[index].titles, in: library).isComplete {
                entries[index].hasGoldFrame = true
                unfinished.remove(entries[index].id)
                confirmFrame(entries[index].id)
            } else {
                unfinished.insert(entries[index].id)
            }
        }
    }

    /// Un échec ne se dit pas : le prochain chargement refait le compte.
    private func confirmFrame(_ id: Int) {
        Task {
            guard (try? await client.markComplete(id)) != nil else { return }
            forgetCache()
        }
    }

    private func indexChanged() {
        var index: [String: Int] = [:]
        // Les réalisateurs d'abord, puis dans l'ordre d'arrivée.
        for role in [ArtistRole.director, .actor] {
            for entry in entries where entry.artist.role == role {
                for title in entry.titles {
                    let key = "\(title.mediaType.rawValue)-\(title.tmdbId)"
                    if index[key] == nil { index[key] = entry.id }
                }
                for release in entry.releases where index[release.item.id] == nil {
                    index[release.item.id] = entry.id
                }
            }
        }
        artistByEntryID = index
    }
}
