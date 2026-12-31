import Combine
import Foundation
import FirebaseAuth
import FirebaseFirestore

final class LibraryStore: ObservableObject {
    /// Ce qu'un film peut devenir depuis une fiche : vu, à voir, ou rien.
    ///
    /// Dans le corps de la classe et non dans l'extension privée plus bas :
    /// `pendingStatusByItemID` et `pendingStatus(for:)` le donnent à lire au
    /// reste de l'app, et un type privé ne peut pas transparaître dans une
    /// déclaration qui ne l'est pas.
    enum MediaStatus: String {
        case toWatch, seen, none
    }

    @Published private(set) var galleryItems: [GalleryEntry] = [] {
        didSet { galleryIndex = LibraryIndex(galleryItems.map { (id: $0.id, mediaType: $0.mediaType, tmdbId: $0.tmdbId) }) }
    }
    @Published private(set) var watchlistItems: [WatchlistEntry] = [] {
        didSet { watchlistIndex = LibraryIndex(watchlistItems.map { (id: $0.id, mediaType: $0.mediaType, tmdbId: $0.tmdbId) }) }
    }
    /// Chaque affiche demande si son film est rangé, à chaque rendu : parcourir
    /// une galerie de mille films pour cent affiches se sentait au défilement.
    private var galleryIndex = LibraryIndex([])
    private var watchlistIndex = LibraryIndex([])
    /// Les identifiants de la galerie, films et saisons : de quoi compter les
    /// films vus d'un artiste sans reparcourir la galerie à chaque portrait.
    var galleryIDs: Set<String> { galleryIndex.ids }
    /// Les plateformes que l'utilisateur a déclaré avoir chez lui.
    ///
    /// Vide ne veut pas dire « toutes » mais « pas encore déclaré » : chaque
    /// écran qui s'en sert doit alors cesser de filtrer plutôt que de tout
    /// exclure. C'est ce qui rend « Disponible chez vous » signifiant.
    ///
    /// Lue avec les plateformes du pays courant (`usePlatforms`) : le compte
    /// garde aussi celles qui n'y existent pas, voir `storedPlatformIDs`.
    @Published private(set) var preferredPlatformIDs: Set<String> = []
    /// La sélection telle qu'elle est enregistrée, tous pays confondus.
    private var storedPlatformIDs: Set<String> = [] {
        didSet { refreshPreferredPlatforms() }
    }
    /// Les plateformes du pays courant, données par `MediaCatalog`.
    private var localPlatforms: [StreamingPlatform] = []
    /// Genres que l'utilisateur ne veut jamais voir proposés.
    @Published private(set) var bannedGenreIDs: Set<Int> = []
    /// Le badge choisi comme signature du profil.
    @Published private(set) var displayedBadgeID: String?
    /// Passe à `true` dès la première réponse du listener Firestore, même si
    /// la galerie est vide. C'est le seul signal fiable pour distinguer « le
    /// premier chargement vient d'arriver » d'un vrai ajout de film — sans
    /// lui, la transition 0 → N du premier chargement se ferait passer pour
    /// un ajout massif aux yeux de tout ce qui célèbre la progression.
    @Published private(set) var hasLoadedGalleryOnce = false
    /// Le premier instantané de la watchlist est arrivé. Avant, une liste
    /// vide ne dit pas « rien en attente » mais « pas encore chargé ».
    @Published private(set) var hasLoadedWatchlistOnce = false
    /// Même rôle pour les préférences, et pour un besoin précis : l'accueil est préchargé
    /// pendant l'ouverture de l'app, avant que le moindre écran n'existe, et « populaire »
    /// dépend des plateformes déclarées. Sans ce signal, le préchargement partirait sur une
    /// liste vide et l'écran se corrigerait sous les yeux de l'utilisateur.
    @Published private(set) var hasLoadedPreferencesOnce = false
    /// Les films dont le statut est en cours d'écriture, et l'état visé par chacun.
    ///
    /// Marquer un film « vu » ne change rien localement : la requête part vers le backend, qui
    /// écrit dans Firestore, dont le listener revient enfin peupler `galleryItems`. Tant que
    /// cette boucle n'est pas bouclée, l'écran n'a strictement rien à montrer. C'est ce que
    /// cette table répare.
    ///
    /// L'attente ne prend d'ailleurs pas fin au retour de la requête mais à l'instant où les
    /// listeners l'ont répercutée : ce sont eux que l'écran affiche. Sans cette nuance,
    /// l'indicateur s'éteindrait deux ou trois dixièmes de seconde avant que le bouton ne
    /// bascule, ce qui se lit comme un raté.
    @Published private(set) var pendingStatusByItemID: [String: MediaStatus] = [:]
    /// Les avis en cours d'écriture, et celui visé par chacun. Même
    /// mécanique que le statut : rien n'est montré comme acquis avant que le
    /// listener ne l'ait répercuté, mais l'attente reste lisible tuile par
    /// tuile. La valeur visée ne sert qu'à savoir quand l'attente prend fin ;
    /// l'affichage n'en dérive rien (voir `isLoved`), il lit `isLovePending`.
    @Published private var pendingLoveByItemID: [String: Opinion] = [:]
    /// Le nombre de vues visé par une écriture en cours, film par film. Même
    /// règle que le cœur : le compteur ne bouge qu'au retour de Firestore.
    @Published private var pendingViewCountByItemID: [String: Int] = [:]
    /// Ce qui quitte la seule watchlist, la galerie gardant le film : « je
    /// l'ai revu », ou « retirer » sur un film à revoir. L'attente prend fin à
    /// la sortie de la watchlist, puisque la galerie, elle, ne bouge pas.
    private var pendingRewatchExits: Set<String> = []
    /// L'épisode à lancer visé par une écriture en cours, saison par saison.
    /// Même règle que le statut : la ligne ne passe à l'épisode suivant qu'une
    /// fois Firestore revenu, et l'attente se montre en place d'ici là.
    @Published private(set) var pendingNextEpisodeByItemID: [String: Int] = [:]
    /// Les « 90 jours de plus » en cours d'écriture, et l'échéance d'avant :
    /// l'attente prend fin quand Firestore en raconte une plus lointaine.
    @Published private(set) var pendingRenewalByItemID: [String: Date] = [:]
    /// La dernière prolongation, une fois confirmée par Firestore. La ligne
    /// change alors de groupe : sans un mot, on la croirait retirée.
    @Published private(set) var lastRenewal: WatchlistRenewal?
    /// Ce qui vient de quitter la watchlist, une fois le serveur d'accord : de
    /// quoi proposer « Annuler ».
    @Published private(set) var lastRemoval: WatchlistRemoval?
    /// Les titres sortis de la watchlist parce qu'on les a dits vus. « Je ne
    /// l'ai pas vu, en fait » les y remet, au lieu de les perdre.
    private var leftBySeen: [String: WatchlistEntry] = [:]
    @Published private(set) var errorMessage: String?
    /// Une écriture demandée par la personne qui n'a pas abouti : statut,
    /// cœur, épisode, réglage. Le bouton revient à son état d'avant, et sans
    /// ce signal rien ne disait pourquoi. Les erreurs d'écoute, elles, restent
    /// dans `errorMessage` : une déconnexion en produit, sans rien à annoncer.
    @Published private(set) var writeFailure: WriteFailure?

    func acknowledgeWriteFailure(_ id: UUID) {
        if writeFailure?.id == id { writeFailure = nil }
    }

    private var authStateHandle: AuthStateDidChangeListenerHandle?
    private var galleryListener: ListenerRegistration?
    private var watchlistListener: ListenerRegistration?
    private var preferencesListener: ListenerRegistration?
    private var profileListener: ListenerRegistration?
    private var hasStarted = false

    init() {
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        observeAuthState()
    }

    deinit {
        if let authStateHandle {
            Auth.auth().removeStateDidChangeListener(authStateHandle)
        }
        galleryListener?.remove()
        watchlistListener?.remove()
        preferencesListener?.remove()
        profileListener?.remove()
    }

    /// Attend la première réponse de Firestore sur les préférences, sans jamais bloquer plus
    /// que la durée donnée.
    ///
    /// L'attente est bornée parce que le préchargement doit démarrer même si le réseau ne
    /// répond pas : au pire on part sur une liste vide, et « populaire » se corrigera comme il
    /// le faisait déjà. La boucle est délibérément naïve — pas de pont Combine, pas de
    /// listener à défaire — puisqu'elle meurt avec la tâche qui l'a lancée.
    @MainActor
    func waitForPreferences(upTo limit: Duration) async {
        guard !hasLoadedPreferencesOnce else { return }
        let deadline = ContinuousClock.now.advanced(by: limit)
        while !hasLoadedPreferencesOnce, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(40))
        }
    }

    /// L'état visé pour ce film, si une écriture est en cours.
    func pendingStatus(for item: MediaItem) -> MediaStatus? {
        pendingStatusByItemID[item.id]
    }

    /// Vrai pour un film ou une saison en galerie — et pour le dossier d'une
    /// série dès qu'une de ses saisons y est. C'est ce qui fait que le point
    /// plein d'une affiche de série dit « tu la connais » sans qu'aucun écran
    /// n'ait à le calculer.
    func isInGallery(_ item: MediaItem) -> Bool {
        galleryIndex.contains(item)
    }

    /// Les films seuls de la galerie.
    ///
    /// **Les séries sont tenues à l'écart de CinéMatch**, et donc de tout ce qui
    /// le nourrit ou le garde : la Porte, ses artéfacts, les distinctions et
    /// les badges. Chacun de ces écrans compte des films, et doit lire ceci
    /// plutôt que `galleryItems`.
    var galleryFilms: [GalleryEntry] {
        galleryItems.filter { $0.mediaType == .movie }
    }

    /// Les films seuls de la watchlist, pour la même raison.
    var watchlistFilms: [WatchlistEntry] {
        watchlistItems.filter { $0.mediaType == .movie }
    }

    /// Ce que les badges lisent. Les films seuls, là aussi.
    var badgeFacts: BadgeFacts {
        BadgeFacts(films: galleryFilms, watchlistCount: hasLoadedWatchlistOnce ? watchlistFilms.count : nil)
    }

    /// Les saisons d'une série déjà rangées, de part et d'autre.
    func seasons(ofSeries tvId: Int) -> (gallery: [GalleryEntry], watchlist: [WatchlistEntry]) {
        (
            galleryItems.filter { $0.mediaType == .tv && $0.tmdbId == tvId },
            watchlistItems.filter { $0.mediaType == .tv && $0.tmdbId == tvId }
        )
    }

    /// Un film déjà vu, remis dans la watchlist par « Revoir ». Il est alors
    /// des deux côtés.
    func isToRewatch(_ item: MediaItem) -> Bool {
        watchlistEntry(for: item)?.isRewatch == true
    }

    /// Combien de fois un film de la galerie a été vu. `0` hors de la galerie.
    func viewCount(of item: MediaItem) -> Int {
        galleryItems.first { $0.id == item.id }?.viewCount ?? 0
    }

    func isViewCountPending(id: String) -> Bool {
        pendingViewCountByItemID[id] != nil
    }

    /// Remet un film vu dans la watchlist, sans toucher à la galerie : son
    /// cœur, sa date et son compteur y restent.
    func rewatch(_ item: MediaItem) {
        guard isInGallery(item), !isInWatchlist(item), pendingStatusByItemID[item.id] == nil else { return }
        setStatus(.toWatch, for: item, options: ["rewatch": true])
    }

    /// Corrige le nombre de vues d'un film de la galerie.
    func setViewCount(_ item: MediaItem, to count: Int) {
        guard GalleryEntry.viewCounts.contains(count), isInGallery(item),
              pendingViewCountByItemID[item.id] == nil else { return }
        pendingViewCountByItemID[item.id] = count

        Task { [weak self] in
            guard let self else { return }
            do {
                try await callSetViewCount(itemID: item.id, count: count)
                // Même filet de sécurité que le cœur.
                try? await Task.sleep(for: .seconds(4))
                await MainActor.run { self.clearPendingViewCount(for: item.id, ifStill: count) }
            } catch {
                await MainActor.run {
                    self.clearPendingViewCount(for: item.id, ifStill: count)
                    self.errorMessage = error.localizedDescription
                    self.writeFailure = WriteFailure()
                }
            }
        }
    }

    /// L'entrée de watchlist d'une saison, si elle y est.
    func watchlistEntry(for item: MediaItem) -> WatchlistEntry? {
        watchlistItems.first { $0.id == item.id }
    }

    /// Le coup de cœur tel que Firestore l'a confirmé, et rien d'autre. Pendant
    /// l'aller-retour le cœur garde son état d'avant et `isLovePending` fait
    /// voir l'attente : l'écran ne montre jamais un cœur que le serveur
    /// pourrait encore refuser (décision du 11 oct. 2026, pas d'optimisme).
    func isLoved(_ item: MediaItem) -> Bool {
        galleryItems.first { $0.id == item.id }?.isLoved == true
    }

    /// Vrai tant qu'une écriture de coup de cœur sur cet élément n'a pas été
    /// répercutée par le listener : de quoi montrer l'attente et bloquer un
    /// second appui.
    func isLovePending(_ item: MediaItem) -> Bool {
        pendingLoveByItemID[item.id] != nil
    }

    /// Même question par identifiant, pour les vues qui tiennent une entrée de
    /// galerie plutôt qu'un `MediaItem`.
    func isLovePending(id: String) -> Bool {
        pendingLoveByItemID[id] != nil
    }

    /// Ce qu'on a pensé d'un titre vu. Le cœur et « pas aimé » s'excluent.
    nonisolated enum Opinion: String, Sendable {
        case loved, disliked, none
    }

    /// L'avis tel que Firestore l'a confirmé.
    func opinion(of item: MediaItem) -> Opinion {
        galleryItems.first { $0.id == item.id }?.opinion ?? .none
    }

    /// L'avis visé par une écriture en cours.
    func pendingOpinion(of item: MediaItem) -> Opinion? {
        pendingLoveByItemID[item.id]
    }

    /// Combien de films portent un cœur — le compte de l'artéfact du Cœur.
    /// Une saison peut porter un cœur ; elle ne compte pas ici, parce que la
    /// Porte ne compte que des films. Seuls les cœurs confirmés comptent.
    var lovedCount: Int {
        galleryFilms.filter(\.isLoved).count
    }

    /// Tout ce qu'on a vu : les films, et une fois chaque série, quel que soit
    /// le nombre de saisons. Le même compte que le profil public.
    var seenTitleCount: Int {
        galleryFilms.count + Set(gallerySeasons.map(\.tmdbId)).count
    }

    /// Les saisons de la galerie, pour la planche des coups de cœur des séries.
    var gallerySeasons: [GalleryEntry] {
        galleryItems.filter { $0.mediaType == .tv }
    }

    /// Combien de saisons portent un cœur : le compte du Cœur de la Porte des
    /// séries, qui compte des saisons parce que c'est là que le cœur se pose.
    var lovedSeasonCount: Int {
        gallerySeasons.filter(\.isLoved).count
    }

    /// Pose ou retire un coup de cœur sur un film déjà en galerie. Sans effet
    /// tant qu'une écriture précédente sur le même élément est en route.
    func setLove(_ item: MediaItem, loved: Bool) {
        setOpinion(item, loved ? .loved : .none)
    }

    /// Pose, change ou retire l'avis sur un titre de la galerie.
    func setOpinion(_ item: MediaItem, _ opinion: Opinion) {
        guard isInGallery(item), pendingLoveByItemID[item.id] == nil else { return }
        pendingLoveByItemID[item.id] = opinion

        Task { [weak self] in
            guard let self else { return }
            do {
                try await callSetGalleryLove(itemID: item.id, opinion: opinion)
                // Même filet de sécurité que le statut : si le document était
                // déjà dans l'état demandé, le listener ne repassera pas.
                try? await Task.sleep(for: .seconds(4))
                await MainActor.run { self.clearPendingLove(for: item.id, ifStill: opinion) }
            } catch {
                await MainActor.run {
                    self.clearPendingLove(for: item.id, ifStill: opinion)
                    self.errorMessage = error.localizedDescription
                    self.writeFailure = WriteFailure()
                }
            }
        }
    }

    /// Enregistre plusieurs coups de cœur d'un geste, et rend la main quand le
    /// serveur les a tous écrits. Vrai si tout est passé. L'écran des coups de
    /// cœur de la Porte s'en sert : il ne se referme qu'une fois enregistré, et
    /// dit lui-même ce qui n'est pas passé.
    func saveLoves(_ changes: [(item: MediaItem, loved: Bool)]) async -> Bool {
        let writes = changes
            .filter { isInGallery($0.item) }
            .map { LibraryWrite.opinion($0.item, $0.loved ? .loved : .none) }
        return await write(writes, announcesFailure: false).isEmpty
    }

    /// Écrit d'un seul geste ce qu'on demande pour les titres cochés, cent par
    /// envoi. Soixante requêtes partaient ensemble, et un échec ne disait pas
    /// sur quels titres.
    ///
    /// - Returns: les identifiants qui n'ont pas été enregistrés.
    @discardableResult
    func write(_ writes: [LibraryWrite], announcesFailure: Bool = true) async -> Set<String> {
        #if DEBUG
        let writes = writes.filter { !isFixture($0.id) }
        #endif
        let gesture = UUID()
        var removed: [String: WatchlistEntry] = [:]
        for write in writes {
            if case .status(.none, let item, _) = write, let entry = watchlistEntry(for: item) {
                removed[item.id] = entry
            }
            markPending(write)
        }

        var failed: Set<String> = []
        for chunk in writes.chunked(into: Self.writeBatchSize) {
            let refused = (try? await callSetLibraryEntries(chunk)) ?? Set(chunk.map(\.id))
            failed.formUnion(refused)
            for write in chunk where refused.contains(write.id) { clearPending(write) }

            let gone = chunk.filter { !refused.contains($0.id) }.compactMap { removed[$0.id] }
            guard !gone.isEmpty else { continue }
            if lastRemoval?.id == gesture {
                lastRemoval?.entries += gone
            } else {
                lastRemoval = WatchlistRemoval(id: gesture, entries: gone)
            }
        }
        if !failed.isEmpty, announcesFailure { writeFailure = WriteFailure(count: failed.count) }

        // Même filet de sécurité que pour un titre seul : le listener met
        // d'ordinaire fin à l'attente bien avant.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self else { return }
            for write in writes where !failed.contains(write.id) { clearPending(write) }
        }
        return failed
    }

    /// Ce que `setlibraryentries` accepte.
    private static let writeBatchSize = 100

    func isInWatchlist(_ item: MediaItem) -> Bool {
        watchlistIndex.contains(item)
    }

    /// Met une saison dans la file en disant d'emblée quel épisode lancer : un
    /// seul aller-retour, celui de `setMediaStatus`.
    func addToWatchlist(_ item: MediaItem, nextEpisode: Int) {
        setStatus(.toWatch, for: item, extras: ["nextEpisode": nextEpisode])
    }

    /// L'épisode à lancer en attente d'écriture, s'il y en a une.
    func pendingNextEpisode(for entry: WatchlistEntry) -> Int? {
        pendingNextEpisodeByItemID[entry.id]
    }

    /// Pose l'épisode à lancer d'une saison déjà dans la file.
    ///
    /// Le dernier épisode n'a pas de suivant : passé lui, c'est la saison qui
    /// est vue, et c'est à l'appelant de la ranger avec `addToGallery`. Cette
    /// méthode refuse donc de dépasser la saison.
    func setNextEpisode(_ entry: WatchlistEntry, to episode: Int) {
        guard entry.isSeason, episode >= 1 else { return }
        // Pas de plafond ici : le nombre d'épisodes rangé peut dater d'avant une
        // rallonge, et le bouton ne faisait alors rien. Le serveur relit TMDB
        // avant de refuser, et son refus s'affiche.
        #if DEBUG
        if isFixture(entry.id) { return }
        #endif
        pendingNextEpisodeByItemID[entry.id] = episode

        Task { [weak self] in
            guard let self else { return }
            do {
                try await callSetNextEpisode(itemID: entry.id, episode: episode)
                try? await Task.sleep(for: .seconds(4))
                await MainActor.run { self.clearPendingNextEpisode(for: entry.id, ifStill: episode) }
            } catch {
                await MainActor.run {
                    self.clearPendingNextEpisode(for: entry.id, ifStill: episode)
                    self.errorMessage = error.localizedDescription
                    self.writeFailure = WriteFailure()
                }
            }
        }
    }

    func isRenewing(_ entry: WatchlistEntry) -> Bool {
        pendingRenewalByItemID[entry.id] != nil
    }

    /// Garde un film 90 jours de plus. Seule l'échéance bouge, côté serveur :
    /// l'entrée garde sa date d'ajout, sa provenance et son épisode.
    func renewWatchlistEntry(_ entry: WatchlistEntry) {
        guard let expiresAt = entry.expiresAt, pendingRenewalByItemID[entry.id] == nil else { return }
        pendingRenewalByItemID[entry.id] = expiresAt

        #if DEBUG
        if isFixture(entry.id) {
            renewFixture(entry)
            return
        }
        #endif

        Task { [weak self] in
            guard let self else { return }
            do {
                let alreadySeen = try await callSetMediaStatus(
                    status: .toWatch,
                    item: entry.mediaItem,
                    // Une entrée partie entre-temps est recréée : la saison
                    // doit y retrouver son épisode.
                    extras: entry.nextEpisode.map { ["nextEpisode": $0] } ?? [:],
                    // Un film à revoir est toujours dans la galerie : sans le
                    // dire, le serveur croirait qu'on vient de le voir.
                    options: ["renew": true, "rewatch": entry.isRewatch]
                )
                if alreadySeen {
                    // Vu entre-temps, sur un autre appareil : rien n'a été
                    // écrit, et la ligne s'en va avec le listener.
                    await MainActor.run {
                        self.clearPendingRenewal(for: entry.id, ifStill: expiresAt)
                        self.lastRenewal = WatchlistRenewal(entry: entry, alreadySeen: true)
                    }
                    return
                }
                // Même filet de sécurité que le statut, pour un serveur qui
                // n'aurait rien changé.
                try? await Task.sleep(for: .seconds(4))
                await MainActor.run { self.clearPendingRenewal(for: entry.id, ifStill: expiresAt) }
            } catch {
                await MainActor.run {
                    self.clearPendingRenewal(for: entry.id, ifStill: expiresAt)
                    self.errorMessage = error.localizedDescription
                    self.writeFailure = WriteFailure()
                }
            }
        }
    }

    func acknowledgeRenewal(_ id: UUID) {
        if lastRenewal?.id == id { lastRenewal = nil }
    }

    func addToGallery(_ item: MediaItem) {
        setStatus(.seen, for: item)
    }

    func addToWatchlist(_ item: MediaItem) {
        setStatus(.toWatch, for: item)
    }

    /// Sort le film de la galerie, et de la watchlist s'il attendait d'être
    /// revu : `everywhere` le demande au serveur, qui sinon ne retire que
    /// l'attente.
    func removeFromGallery(_ item: MediaItem) {
        setStatus(.none, for: item, options: ["everywhere": true])
    }

    /// - Parameter dropsSeries: une saison commencée qu'on retire compte
    ///   d'habitude comme une série arrêtée. Faux pour la retirer seulement.
    func removeFromWatchlist(_ item: MediaItem, dropsSeries: Bool = true) {
        let entry = watchlistEntry(for: item)
        setStatus(.none, for: item, options: dropsSeries ? [:] : ["stopped": false]) { [weak self] in
            guard let self, let entry else { return }
            lastRemoval = WatchlistRemoval(id: UUID(), entries: [entry])
        }
    }

    /// Une saison entrée par un lancement qu'on vient d'annuler : elle ressort
    /// sans compter comme une série arrêtée, ni proposer de la remettre.
    func takeBackFromWatchlist(_ item: MediaItem) {
        Task {
            // Son entrée peut être encore en route : elle passerait après.
            while pendingStatus(for: item) == .toWatch {
                try? await Task.sleep(for: .milliseconds(150))
            }
            setStatus(.none, for: item, options: ["stopped": false])
        }
    }

    /// « Annuler » : les titres reviennent tels qu'ils étaient. Le serveur a
    /// gardé qui les recommandait, la vidéo d'origine et l'épisode en cours.
    func undoRemoval(_ removal: WatchlistRemoval) {
        acknowledgeRemoval(removal.id)
        removal.entries.forEach(restore)
    }

    func acknowledgeRemoval(_ id: UUID) {
        if lastRemoval?.id == id { lastRemoval = nil }
    }

    /// Défait un « vu » dit par erreur. Le titre retourne dans la watchlist
    /// s'il en venait, et sort de la galerie dans tous les cas.
    func undoSeen(_ item: MediaItem) {
        Task {
            // Le « vu » d'abord : partie avant sa réponse, l'annulation
            // pourrait arriver la première, et le film resterait vu.
            while pendingStatusByItemID[item.id] == .seen {
                try? await Task.sleep(for: .milliseconds(150))
            }
            if let entry = leftBySeen.removeValue(forKey: item.id) {
                restore(entry)
            } else {
                removeFromGallery(item)
            }
        }
    }

    private func restore(_ entry: WatchlistEntry) {
        setStatus(
            .toWatch,
            for: entry.mediaItem,
            extras: entry.nextEpisode.map { ["nextEpisode": $0] } ?? [:],
            // `rewatch` pour le cas où le serveur n'aurait plus rien à rendre :
            // le film à revoir garde alors sa place dans la galerie.
            options: ["restore": true, "rewatch": entry.isRewatch]
        )
    }

    func setPreferredPlatforms(_ ids: Set<String>) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        // Canal + coché en France reste au compte pendant un séjour où il
        // n'existe pas, et revient avec le pays.
        let stored = ids.union(StreamingPlatform.unavailable(storedPlatformIDs, in: localPlatforms))
        storedPlatformIDs = stored
        writePreferences(uid: uid, document: "home", data: [
            "preferredPlatformIDs": Array(stored).sorted(),
        ])
    }

    /// Les plateformes du pays ont été chargées, ou le pays a changé.
    func usePlatforms(_ platforms: [StreamingPlatform]) {
        guard !platforms.isEmpty else { return }
        localPlatforms = platforms
        refreshPreferredPlatforms()
    }

    private func refreshPreferredPlatforms() {
        let ids = StreamingPlatform.resolve(storedPlatformIDs, in: localPlatforms)
        if preferredPlatformIDs != ids { preferredPlatformIDs = ids }
    }

    func setBannedGenres(_ ids: Set<Int>) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        bannedGenreIDs = ids
        writePreferences(uid: uid, document: "profile", data: [
            "bannedGenreIds": Array(ids).sorted(),
        ])
    }

    func setDisplayedBadge(_ badgeID: String?) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        displayedBadgeID = badgeID
        writePreferences(uid: uid, document: "profile", data: [
            "displayedBadgeId": badgeID as Any,
        ])
    }

    /// Variante enrichie pour la fiche film, seule à connaître le réalisateur
    /// et la saga — deux champs qu'aucune autre entrée ne peut renseigner et
    /// dont dépendent les badges « Signature » et « L'Intégrale ».
    func addToGallery(
        _ item: MediaItem,
        director: String?,
        collectionID: Int?,
        collectionTotal: Int?
    ) {
        setStatus(.seen, for: item, extras: [
            "director": director as Any,
            "collectionId": collectionID as Any,
            "collectionTotal": collectionTotal as Any,
        ])
    }

    // MARK: - L'avis du lendemain

    /// Ce que l'utilisateur répond le lendemain d'un « Je le regarde ».
    nonisolated enum FilmVerdict: String, Sendable, CaseIterable {
        case loved, liked, disliked, notWatched
    }

    /// Envoie la réponse et rend la main quand le serveur l'a écrite. La fiche
    /// attend ce retour avant de confirmer : rien n'est montré comme acquis
    /// avant (pas de mise à jour optimiste, décision du 11 août 2026).
    func setFilmVerdict(_ item: MediaItem, verdict: FilmVerdict) async throws {
        try await Self.sendFilmVerdict(item: item, verdict: verdict)
        PendingVerdict.clear(tmdbID: item.tmdbId)
        if verdict != .notWatched {
            LocalReminders.cancelVerdict(ifAnyOf: [item.id])
        }
    }

    /// « Pas aimé » dit dans CinéMatch, sur un film déjà vu : rien n'attend la
    /// réponse à l'écran, un échec s'annonce comme les autres écritures.
    func recordDislike(_ item: MediaItem) async {
        do {
            try await setFilmVerdict(item, verdict: .disliked)
        } catch {
            errorMessage = error.localizedDescription
            writeFailure = WriteFailure()
        }
    }

    /// L'appel lui-même, sans instance : les actions d'une notification
    /// arrivent parfois dans une app lancée en arrière-plan, où aucune vue n'a
    /// encore créé de bibliothèque.
    static func sendFilmVerdict(item: MediaItem, verdict: FilmVerdict) async throws {
        guard let url = APIEndpoints.setFilmVerdict() else { throw URLError(.badURL) }
        guard let user = Auth.auth().currentUser else { throw URLError(.userAuthenticationRequired) }
        let token = try await user.getIDToken()

        let body: [String: Any] = [
            "verdict": verdict.rawValue,
            "item": mediaStatusPayload(for: item),
        ]
        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (_, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
    }

    /// La charge d'un film telle que `setMediaStatus` la reçoit : le serveur
    /// la passe au même `sanitizeMediaItem` pour l'avis du lendemain.
    nonisolated static func mediaStatusPayload(for item: MediaItem) -> [String: Any] {
        [
            "id": item.id,
            "tmdbId": item.tmdbId,
            "mediaType": item.mediaType.rawValue,
            "title": item.title,
            "posterPath": item.posterPath as Any,
            "overview": item.overview as Any,
            "voteAverage": item.voteAverage as Any,
            "genreIds": item.genreIds,
            "releaseDate": item.releaseDate as Any,
        ]
    }

    // MARK: - Les notifications du Hall

    /// Les deux préférences de notification que le serveur lit. Les autres
    /// sont locales, l'appareil seul les déclenche.
    struct ServerNotifications: Equatable, Sendable {
        /// Les recommandations et les abonnés.
        var friends = true
        /// Les films qui quittent la watchlist, et les sorties des artistes.
        var updates = true
    }

    /// Toujours les deux ensemble : sans le second, le serveur lui donne la
    /// valeur du premier, comme du temps où un seul réglage les tenait.
    func setServerNotifications(_ choice: ServerNotifications) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        writePreferences(uid: uid, document: "notifications",
                         data: ["social": choice.friends, "updates": choice.updates])
    }

    /// Les valeurs enregistrées. Absent veut dire activé, c'est la règle du
    /// serveur. `nil` si la lecture échoue.
    func serverNotifications() async -> ServerNotifications? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        guard let snapshot = try? await db.collection("users")
            .document(uid)
            .collection("preferences")
            .document("notifications")
            .getDocument() else { return nil }
        let friends = snapshot.data()?["social"] as? Bool ?? true
        return ServerNotifications(
            friends: friends, updates: snapshot.data()?["updates"] as? Bool ?? friends
        )
    }

    // MARK: - Compte

    /// Efface le compte côté serveur, puis termine la session locale. La
    /// déconnexion vient en dernier : sans jeton valide, l'appel échouerait.
    func deleteAccount() async throws {
        let uid = Auth.auth().currentUser?.uid
        _ = try await callAccountFunction(APIEndpoints.deleteAccount())
        // La photo de profil choisie ne vivait que sur ce téléphone : elle part
        // avec le compte.
        if let uid {
            UserDefaults.standard.removeObject(forKey: UserProfileStore.photoKey(uid: uid))
        }
        // Le serveur a oublié l'appareil avec le compte ; les rappels
        // programmés sur le téléphone, eux, partiraient encore.
        LocalReminders.cancelAll()
        PendingVerdict.clear()
        CineMatchEveningStore.clear()
        // La clé de récupération mène à un compte qui n'existe plus.
        if let uid { SessionRestore.forget(uid: uid) }
        // Seule déconnexion qui reste : le compte n'existe plus. L'app
        // revient à l'accueil, comme à la première ouverture.
        try? Auth.auth().signOut()
    }

    private func writePreferences(uid: String, document: String, data: [String: Any]) {
        db.collection("users")
            .document(uid)
            .collection("preferences")
            .document(document)
            .setData(data, merge: true) { [weak self] error in
                guard let error else { return }
                DispatchQueue.main.async {
                    self?.errorMessage = error.localizedDescription
                    self?.writeFailure = WriteFailure()
                }
            }
    }

    private func callAccountFunction(_ url: URL?) async throws -> Data {
        guard let url else { throw URLError(.badURL) }
        guard let user = Auth.auth().currentUser else { throw URLError(.userAuthenticationRequired) }
        let token = try await user.getIDToken()

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data("{}".utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    // MARK: - Temps passé devant l'écran

    var watchTime: WatchTime {
        #if DEBUG
        if let fixture = DebugFixtures.watchTime { return fixture }
        #endif
        return WatchTime(entries: galleryItems)
    }


}

private extension LibraryStore {
    func setStatus(
        _ status: MediaStatus,
        for item: MediaItem,
        extras: [String: Any] = [:],
        options: [String: Any] = [:],
        onSuccess: (() -> Void)? = nil
    ) {
        #if DEBUG
        if isFixture(item.id) { return }
        #endif
        markPending(status, for: item, everywhere: options["everywhere"] != nil)

        Task { [weak self] in
            guard let self else { return }
            do {
                try await callSetMediaStatus(status: status, item: item, extras: extras, options: options)
                onSuccess?()
                // Filet de sécurité. Normalement c'est le listener qui met fin à l'attente,
                // mais il ne se déclenche pas si le document était déjà dans l'état demandé :
                // l'indicateur tournerait alors sans fin pour une action pourtant réussie.
                try? await Task.sleep(for: .seconds(4))
                await MainActor.run { self.clearPendingStatus(for: item.id, ifStill: status) }
            } catch {
                await MainActor.run {
                    self.clearPendingStatus(for: item.id, ifStill: status)
                    self.errorMessage = error.localizedDescription
                    self.writeFailure = WriteFailure()
                }
            }
        }
    }

    private func markPending(_ status: MediaStatus, for item: MediaItem, everywhere: Bool) {
        if status == .seen { leftBySeen[item.id] = watchlistEntry(for: item) }
        pendingStatusByItemID[item.id] = status
        if status != .toWatch, isToRewatch(item), !everywhere {
            pendingRewatchExits.insert(item.id)
        } else {
            pendingRewatchExits.remove(item.id)
        }
    }

    func markPending(_ write: LibraryWrite) {
        switch write {
        case .status(let status, let item, let options):
            markPending(status, for: item, everywhere: options.contains(.everywhere))
        case .opinion(let item, let opinion):
            pendingLoveByItemID[item.id] = opinion
        case .renew(let entry):
            if let expiresAt = entry.expiresAt { pendingRenewalByItemID[entry.id] = expiresAt }
        }
    }

    func clearPending(_ write: LibraryWrite) {
        switch write {
        case .status(let status, let item, _): clearPendingStatus(for: item.id, ifStill: status)
        case .opinion(let item, let opinion): clearPendingLove(for: item.id, ifStill: opinion)
        case .renew(let entry):
            if let expiresAt = entry.expiresAt { clearPendingRenewal(for: entry.id, ifStill: expiresAt) }
        }
    }

    /// - Returns: les identifiants que le serveur n'a pas pu écrire.
    func callSetLibraryEntries(_ writes: [LibraryWrite]) async throws -> Set<String> {
        guard let url = APIEndpoints.setLibraryEntries() else { throw URLError(.badURL) }
        guard let user = Auth.auth().currentUser else { throw URLError(.userAuthenticationRequired) }
        let token = try await user.getIDToken()

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["entries": writes.map(\.payload)])

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return Set(reply?["failed"] as? [String] ?? [])
    }

    /// Retire de l'attente tout ce que les listeners ont déjà répercuté.
    private func resolvePendingStatuses() {
        guard !pendingStatusByItemID.isEmpty else { return }
        pendingStatusByItemID = pendingStatusByItemID.filter { id, target in
            if pendingRewatchExits.contains(id) {
                return watchlistItems.contains { $0.id == id }
            }
            switch target {
            case .seen:
                return !galleryItems.contains { $0.id == id }
            case .toWatch:
                return !watchlistItems.contains { $0.id == id }
            case .none:
                return galleryItems.contains { $0.id == id }
                    || watchlistItems.contains { $0.id == id }
            }
        }
    }

    /// Même résolution pour les cœurs : l'attente prend fin quand Firestore
    /// raconte l'état demandé — ou quand le film a quitté la galerie, auquel
    /// cas il n'y a plus rien à attendre.
    private func resolvePendingLoves() {
        guard !pendingLoveByItemID.isEmpty else { return }
        pendingLoveByItemID = pendingLoveByItemID.filter { id, target in
            guard let entry = galleryItems.first(where: { $0.id == id }) else { return false }
            return entry.opinion != target
        }
    }

    private func resolvePendingViewCounts() {
        guard !pendingViewCountByItemID.isEmpty else { return }
        pendingViewCountByItemID = pendingViewCountByItemID.filter { id, target in
            guard let entry = galleryItems.first(where: { $0.id == id }) else { return false }
            return entry.viewCount != target
        }
    }

    private func clearPendingViewCount(for id: String, ifStill target: Int) {
        guard pendingViewCountByItemID[id] == target else { return }
        pendingViewCountByItemID.removeValue(forKey: id)
    }

    func callSetViewCount(itemID: String, count: Int) async throws {
        guard let url = APIEndpoints.setViewCount() else { throw URLError(.badURL) }
        guard let user = Auth.auth().currentUser else { throw URLError(.userAuthenticationRequired) }
        let token = try await user.getIDToken()

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["itemId": itemID, "count": count])

        let (_, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
    }

    /// L'attente prend fin quand Firestore raconte l'épisode visé — ou quand la
    /// saison a quitté la file, auquel cas il n'y a plus rien à attendre.
    private func resolvePendingNextEpisodes() {
        guard !pendingNextEpisodeByItemID.isEmpty else { return }
        pendingNextEpisodeByItemID = pendingNextEpisodeByItemID.filter { id, target in
            guard let entry = watchlistItems.first(where: { $0.id == id }) else { return false }
            return entry.nextEpisode != target
        }
    }

    private func clearPendingNextEpisode(for id: String, ifStill target: Int) {
        guard pendingNextEpisodeByItemID[id] == target else { return }
        pendingNextEpisodeByItemID.removeValue(forKey: id)
    }

    /// L'attente prend fin quand l'échéance a reculé, ou quand l'entrée a
    /// quitté la file. Dans le premier cas seulement, il y a de quoi l'annoncer.
    private func resolvePendingRenewals() {
        for (id, previous) in pendingRenewalByItemID {
            let entry = watchlistItems.first { $0.id == id }
            if let entry, let expiresAt = entry.expiresAt, expiresAt <= previous { continue }
            pendingRenewalByItemID.removeValue(forKey: id)
            if let entry, entry.expiresAt != nil {
                lastRenewal = WatchlistRenewal(entry: entry)
            }
        }
    }

    private func clearPendingRenewal(for id: String, ifStill previous: Date) {
        guard pendingRenewalByItemID[id] == previous else { return }
        pendingRenewalByItemID.removeValue(forKey: id)
    }

    func callSetNextEpisode(itemID: String, episode: Int) async throws {
        guard let url = APIEndpoints.setNextEpisode() else { return }
        guard let user = Auth.auth().currentUser else { return }
        let token = try await user.getIDToken()

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "itemId": itemID, "nextEpisode": episode,
        ])

        let (_, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
    }

    private func clearPendingLove(for id: String, ifStill target: Opinion) {
        guard pendingLoveByItemID[id] == target else { return }
        pendingLoveByItemID.removeValue(forKey: id)
    }

    func callSetGalleryLove(itemID: String, opinion: Opinion) async throws {
        guard let url = APIEndpoints.setGalleryLove() else { return }
        guard let user = Auth.auth().currentUser else { return }
        let token = try await user.getIDToken()

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "itemId": itemID, "opinion": opinion.rawValue,
        ])

        let (_, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
    }

    /// `ifStill` protège du cas où l'utilisateur a retouché le bouton entre-temps : le filet
    /// de sécurité de l'action précédente ne doit pas éteindre l'attente de la suivante.
    private func clearPendingStatus(for id: String, ifStill target: MediaStatus) {
        guard pendingStatusByItemID[id] == target else { return }
        pendingStatusByItemID.removeValue(forKey: id)
    }

    /// - Returns: vrai si le film demandé « à voir » avait déjà été vu, auquel
    ///   cas le serveur n'a rien écrit. Seul `renew` peut le rendre.
    @discardableResult
    func callSetMediaStatus(
        status: MediaStatus,
        item: MediaItem,
        extras: [String: Any] = [:],
        options: [String: Any] = [:]
    ) async throws -> Bool {
        guard let url = APIEndpoints.setMediaStatus() else { return false }
        guard let user = Auth.auth().currentUser else { return false }
        let token = try await user.getIDToken()

        var payload: [String: Any] = [
            "id": item.id,
            "tmdbId": item.tmdbId,
            "mediaType": item.mediaType.rawValue,
            "title": item.title,
            "posterPath": item.posterPath as Any,
            "overview": item.overview as Any,
            "voteAverage": item.voteAverage as Any,
            "genreIds": item.genreIds,
            "releaseDate": item.releaseDate as Any
        ]
        payload.merge(extras) { _, extra in extra }

        // `extras` décrit l'élément, `options` l'écriture.
        var body: [String: Any] = ["status": status.rawValue, "item": payload]
        body.merge(options) { _, option in option }

        var request = await URLRequest(backend: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return reply?["alreadySeen"] as? Bool ?? false
    }

    var db: Firestore { Firestore.firestore() }

    /// La Porte de CinéMatch, ses célébrations et les paliers du deck sont un
    /// état de compte, pas d'appareil : un autre compte qui se connecte sur ce
    /// téléphone ne doit pas les hériter.
    ///
    /// L'effacement n'a lieu qu'au vrai changement de compte. Fait à chaque
    /// événement de connexion, lancement compris, il viderait la Porte en
    /// cache à chaque ouverture de l'app.
    private static let lastAccountKey = "library.lastAccountID"

    private static func adoptAccount(_ uid: String) {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: lastAccountKey) != uid else { return }
        // Les anciens noms de la Porte, à cinq puis quatre étapes.
        let legacy = [
            "cinematch.door", "cinematch.seriesDoor",
            "cinematch.door.v2", "cinematch.seriesDoor.v2",
            "cinematch.door.v3", "cinematch.seriesDoor.v3",
        ]
        for key in legacy + DoorStore.accountScopedKeys + SwipeDeckView.accountScopedKeys
            + BadgesViewModel.accountScopedKeys + [WatchlistView.ruleSeenKey] {
            defaults.removeObject(forKey: key)
        }
        defaults.set(uid, forKey: lastAccountKey)
    }

    func observeAuthState() {
        authStateHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.galleryListener?.remove()
                self.watchlistListener?.remove()
                self.preferencesListener?.remove()
                self.profileListener?.remove()
                self.galleryItems = []
                self.watchlistItems = []
                self.storedPlatformIDs = []
                self.bannedGenreIDs = []
                self.displayedBadgeID = nil
                self.hasLoadedGalleryOnce = false
                self.hasLoadedWatchlistOnce = false
                self.hasLoadedPreferencesOnce = false
                self.pendingStatusByItemID = [:]
                self.pendingLoveByItemID = [:]
                self.pendingViewCountByItemID = [:]
                self.pendingRewatchExits = []
                self.pendingNextEpisodeByItemID = [:]
                self.pendingRenewalByItemID = [:]
                self.lastRenewal = nil
                self.lastRemoval = nil
                self.leftBySeen = [:]
                self.errorMessage = nil
                self.writeFailure = nil

                guard let uid = user?.uid else {
                    // Déconnexion ou compte supprimé.
                    CineMatchLiveActivity.endAll()
                    NotificationRouter.shared.discardPending()
                    return
                }
                Self.adoptAccount(uid)
                self.startGalleryListener(uid: uid)
                self.startWatchlistListener(uid: uid)
                self.startPreferencesListener(uid: uid)
                self.startProfileListener(uid: uid)
            }
        }
    }

    func startGalleryListener(uid: String) {
        galleryListener = db.collection("users")
            .document(uid)
            .collection("gallery")
            .addSnapshotListener { [weak self] snapshot, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let error {
                        self.errorMessage = error.localizedDescription
                        return
                    }
                    let docs = snapshot?.documents ?? []
                    self.galleryItems = docs.compactMap { self.galleryEntry(from: $0.data()) }
                        .sorted(by: { $0.addedAt > $1.addedAt })
                    self.hasLoadedGalleryOnce = true
                    self.resolvePendingStatuses()
                    self.resolvePendingLoves()
                    self.resolvePendingViewCounts()
                    // Le film du « Je le regarde » est rangé, d'ici ou d'ailleurs :
                    // la question du lendemain n'a plus d'objet.
                    // Sauf s'il attend d'être revu : il était en galerie
                    // avant ce soir.
                    self.cancelAnsweredVerdict()
                }
            }
    }

    /// Les deux listes chargées : sans la watchlist, on ne sait pas encore
    /// quels films attendent d'être revus.
    private func cancelAnsweredVerdict() {
        guard hasLoadedGalleryOnce, hasLoadedWatchlistOnce else { return }
        let toRewatch = Set(watchlistItems.filter(\.isRewatch).map(\.id))
        LocalReminders.cancelVerdict(ifAnyOf: galleryIDs.subtracting(toRewatch))
    }

    func startWatchlistListener(uid: String) {
        watchlistListener = db.collection("users")
            .document(uid)
            .collection("watchlist")
            .addSnapshotListener { [weak self] snapshot, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let error {
                        self.errorMessage = error.localizedDescription
                        return
                    }
                    let docs = snapshot?.documents ?? []
                    self.watchlistItems = docs.compactMap { self.watchlistEntry(from: $0.data()) }
                        .sorted(by: { $0.addedAt > $1.addedAt })
                    #if DEBUG
                    if let fixture = DebugFixtures.watchlist() { self.watchlistItems = fixture }
                    #endif
                    self.resolvePendingStatuses()
                    self.resolvePendingNextEpisodes()
                    self.resolvePendingRenewals()
                    self.hasLoadedWatchlistOnce = true
                    self.cancelAnsweredVerdict()
                }
            }
    }

    func startPreferencesListener(uid: String) {
        preferencesListener = db.collection("users")
            .document(uid)
            .collection("preferences")
            .document("home")
            .addSnapshotListener { [weak self] snapshot, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let error {
                        self.errorMessage = error.localizedDescription
                        return
                    }
                    // Absence de document = rien de déclaré. On ne pré-coche
                    // plus toutes les plateformes : « toutes » rendait le
                    // filtre de l'accueil inopérant et « Disponible chez vous »
                    // vide de sens.
                    guard let snapshot, snapshot.exists else {
                        self.storedPlatformIDs = []
                        self.hasLoadedPreferencesOnce = true
                        return
                    }
                    let ids = snapshot.data()?["preferredPlatformIDs"] as? [String] ?? []
                    self.storedPlatformIDs = Set(ids).subtracting(StreamingPlatform.retiredProviderIDs)
                    self.hasLoadedPreferencesOnce = true
                }
            }
    }

    func startProfileListener(uid: String) {
        profileListener = db.collection("users")
            .document(uid)
            .collection("preferences")
            .document("profile")
            .addSnapshotListener { [weak self] snapshot, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let error {
                        self.errorMessage = error.localizedDescription
                        return
                    }
                    guard let data = snapshot?.data(), snapshot?.exists == true else {
                        self.bannedGenreIDs = []
                        self.displayedBadgeID = nil
                        return
                    }
                    self.bannedGenreIDs = Set(data["bannedGenreIds"] as? [Int] ?? [])
                    self.displayedBadgeID = data["displayedBadgeId"] as? String
                }
            }
    }

    // Les encodeurs Swift → Firestore ont disparu avec l'écriture directe : tout
    // passe désormais par la fonction `setMediaStatus`, qui compose le document
    // côté serveur. Seuls les décodeurs restent, pour les écoutes temps réel.

    func galleryEntry(from data: [String: Any]) -> GalleryEntry? {
        guard
            let id = data["id"] as? String,
            let tmdbId = data["tmdbId"] as? Int,
            let mediaTypeRaw = data["mediaType"] as? String,
            let mediaType = MediaType(rawValue: mediaTypeRaw),
            let title = data["title"] as? String
        else {
            return nil
        }

        let addedAt: Date
        if let timestamp = data["addedAt"] as? Timestamp {
            addedAt = timestamp.dateValue()
        } else {
            addedAt = Date.distantPast
        }

        return GalleryEntry(
            id: id,
            tmdbId: tmdbId,
            mediaType: mediaType,
            title: title,
            posterPath: data["posterPath"] as? String,
            overview: data["overview"] as? String,
            voteAverage: data["voteAverage"] as? Double,
            genreIds: data["genreIds"] as? [Int] ?? [],
            releaseDate: data["releaseDate"] as? String,
            addedAt: addedAt,
            lovedAt: (data["lovedAt"] as? Timestamp)?.dateValue(),
            dislikedAt: (data["dislikedAt"] as? Timestamp)?.dateValue(),
            seasonFacts: mediaType == .tv ? SeasonFacts(document: data) : nil,
            runtime: data["runtime"] as? Int,
            director: data["director"] as? String,
            collectionId: data["collectionId"] as? Int,
            collectionTotal: data["collectionTotal"] as? Int,
            viewCount: max(1, data["viewCount"] as? Int ?? 1)
        )
    }

    func watchlistEntry(from data: [String: Any]) -> WatchlistEntry? {
        guard
            let id = data["id"] as? String,
            let tmdbId = data["tmdbId"] as? Int,
            let mediaTypeRaw = data["mediaType"] as? String,
            let mediaType = MediaType(rawValue: mediaTypeRaw),
            let title = data["title"] as? String
        else {
            return nil
        }

        let addedAt: Date
        if let timestamp = data["addedAt"] as? Timestamp {
            addedAt = timestamp.dateValue()
        } else {
            addedAt = Date.distantPast
        }

        return WatchlistEntry(
            id: id,
            tmdbId: tmdbId,
            mediaType: mediaType,
            title: title,
            posterPath: data["posterPath"] as? String,
            overview: data["overview"] as? String,
            voteAverage: data["voteAverage"] as? Double,
            genreIds: data["genreIds"] as? [Int] ?? [],
            releaseDate: data["releaseDate"] as? String,
            addedAt: addedAt,
            recommendedBy: recommenders(from: data["recommendedBy"]),
            seasonFacts: mediaType == .tv ? SeasonFacts(document: data) : nil,
            nextEpisode: data["nextEpisode"] as? Int,
            socialSources: socialSources(from: data["socialSources"]),
            expiresAt: (data["expiresAt"] as? Timestamp)?.dateValue(),
            isRewatch: data["rewatch"] as? Bool ?? false
        )
    }

    /// Les vidéos d'origine, écrites par `addSharedToWatchlist`. Une ligne
    /// illisible est ignorée sans faire tomber l'entrée : le film reste dans
    /// la liste, il perd seulement son lien.
    func socialSources(from raw: Any?) -> [SocialSource] {
        guard let rows = raw as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard let platformRaw = row["platform"] as? String,
                  let platform = SocialSource.Platform(rawValue: platformRaw),
                  let urlString = row["url"] as? String,
                  let url = URL(string: urlString),
                  url.scheme == "https"
            else { return nil }
            return SocialSource(
                platform: platform,
                url: url,
                author: row["author"] as? String,
                at: (row["at"] as? Timestamp)?.dateValue() ?? .distantPast
            )
        }
        .sorted { $0.at > $1.at }
    }

    /// La provenance, écrite par `respondToSuggestion`. Absente sur toute
    /// entrée ajoutée par soi-même — c'est ce qui distingue la section
    /// « Recommandés par vos amis » du reste de la watchlist.
    func recommenders(from raw: Any?) -> [Recommender] {
        guard let rows = raw as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard let uid = row["uid"] as? String else { return nil }
            let at: Date
            if let stamp = row["at"] as? Timestamp {
                at = stamp.dateValue()
            } else {
                at = .distantPast
            }
            return Recommender(
                uid: uid,
                displayName: (row["displayName"] as? String) ?? String(localized: "Quelqu'un", bundle: .app),
                avatarURL: PublicProfile.trustedAvatarURL(row["avatarURL"]),
                at: at
            )
        }
        .sorted { $0.at > $1.at }
    }
}

#if DEBUG
private extension LibraryStore {
    /// Les entrées de `-debugData worst` portent de vrais identifiants : un
    /// geste sur elles ne doit rien écrire dans le compte.
    func isFixture(_ id: String) -> Bool {
        DebugFixtures.watchlist()?.contains { $0.id == id } == true
    }

    /// Le trajet d'une vraie écriture : une attente, puis la liste revient
    /// avec la nouvelle échéance.
    func renewFixture(_ entry: WatchlistEntry) {
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            watchlistItems = watchlistItems.map { item in
                item.id == entry.id ? item.renewed(until: .now.addingTimeInterval(90 * 86400)) : item
            }
            resolvePendingRenewals()
        }
    }
}

private extension WatchlistEntry {
    func renewed(until expiresAt: Date) -> WatchlistEntry {
        WatchlistEntry(
            id: id, tmdbId: tmdbId, mediaType: mediaType, title: title, posterPath: posterPath,
            overview: overview, voteAverage: voteAverage, genreIds: genreIds, releaseDate: releaseDate,
            addedAt: addedAt, recommendedBy: recommendedBy, seasonFacts: seasonFacts,
            nextEpisode: nextEpisode, socialSources: socialSources, expiresAt: expiresAt, isRewatch: isRewatch
        )
    }
}
#endif

/// Une écriture que la personne a demandée et qui n'a pas abouti.
struct WriteFailure: Identifiable, Equatable {
    let id = UUID()
    /// Combien de titres, pour une sélection.
    var count = 1
}

/// Ce qu'on demande pour un titre d'une sélection.
enum LibraryWrite {
    enum StatusOption: String {
        /// Hors de la galerie aussi, et pas seulement de l'attente.
        case everywhere
        /// Un film déjà vu, remis à voir sans quitter la galerie.
        case rewatch
        /// Retirer une saison commencée sans dire la série arrêtée.
        case keepsSeries
    }

    case status(LibraryStore.MediaStatus, MediaItem, Set<StatusOption> = [])
    case opinion(MediaItem, LibraryStore.Opinion)
    /// 90 jours de plus.
    case renew(WatchlistEntry)

    var id: String {
        switch self {
        case .status(_, let item, _), .opinion(let item, _): item.id
        case .renew(let entry): entry.id
        }
    }

    /// La même forme que l'appel d'un titre seul.
    var payload: [String: Any] {
        switch self {
        case .status(let status, let item, let options):
            var body: [String: Any] = [
                "status": status.rawValue, "item": LibraryStore.mediaStatusPayload(for: item),
            ]
            if options.contains(.everywhere) { body["everywhere"] = true }
            if options.contains(.rewatch) { body["rewatch"] = true }
            if options.contains(.keepsSeries) { body["stopped"] = false }
            return body
        case .opinion(let item, let opinion):
            return ["itemId": item.id, "opinion": opinion.rawValue]
        case .renew(let entry):
            var item = LibraryStore.mediaStatusPayload(for: entry.mediaItem)
            if let episode = entry.nextEpisode { item["nextEpisode"] = episode }
            return [
                "status": LibraryStore.MediaStatus.toWatch.rawValue, "item": item,
                "renew": true, "rewatch": entry.isRewatch,
            ]
        }
    }
}

/// Ce qu'est devenu un « 90 jours de plus » : le film gardé, tel que Firestore
/// l'a confirmé, ou un film qu'on avait déjà vu.
struct WatchlistRenewal: Identifiable, Equatable {
    let id = UUID()
    let entry: WatchlistEntry
    var alreadySeen = false
}

/// Les titres retirés de la watchlist d'un même geste, tels qu'ils étaient.
struct WatchlistRemoval: Identifiable, Equatable {
    let id: UUID
    var entries: [WatchlistEntry]
}

/// Ce qui est rangé, consultable sans parcourir la liste. Une série compte dès
/// qu'une de ses saisons est là.
private struct LibraryIndex {
    let ids: Set<String>
    private let seriesIDs: Set<Int>

    init(_ entries: [(id: String, mediaType: MediaType, tmdbId: Int)]) {
        ids = Set(entries.map(\.id))
        seriesIDs = Set(entries.filter { $0.mediaType == .tv }.map(\.tmdbId))
    }

    func contains(_ item: MediaItem) -> Bool {
        item.isSeries ? seriesIDs.contains(item.tmdbId) : ids.contains(item.id)
    }
}
