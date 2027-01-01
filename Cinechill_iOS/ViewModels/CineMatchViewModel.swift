//
//  CineMatchViewModel.swift
//  Cinechill_iOS
//

import Foundation

/// Le parcours CinéMatch : un style, un de ses films comme point de départ,
/// un second film pour préciser la direction, une retouche (« Comme Heat,
/// mais… ? »), puis cinq films proches. Ou, en un geste, la proposition du
/// jour. Ou « Un film comme… » : un film trouvé par recherche, puis les cinq.
///
/// Les deux questions et les quatre comparaisons du soir ont laissé la place
/// à ces deux touchers (lot 1, octobre 2026). Mesurées, les questions ne
/// départageaient presque rien. Un film qu'on aime dit d'un coup ce qu'on
/// cherche ce soir, et le moteur sait trouver ce qui lui ressemble.
///
/// Le même parcours sert les séries, sur l'autre profil.
///
/// Le moteur est sur le serveur. Ce ViewModel ne classe rien : il tient la
/// séance (le style, le film de départ, les films marqués parmi les cinq) et
/// la transmet. Aucune mise à jour optimiste : chaque attente est un état
/// visible (`isLoadingStyles`, `pendingStyle`, `isLoadingStarters`,
/// `.loadingFive`, `.daily` sans film), et l'écran ne change qu'une fois la
/// réponse arrivée.
@Observable
@MainActor
final class CineMatchViewModel {
    /// `.style` et `.anchor` sont les deux écrans du départ ; `.refine`
    /// (« Plutôt du côté de… ? ») et `.tweak` (« Comme Heat, mais… ? »)
    /// affinent, et se passent quand le serveur n'a rien à y proposer ;
    /// `.reference` est la recherche de « Un film comme… », et `.recall` sa
    /// question (« Tu veux retrouver quoi de Shrek ? ») ; `.loadingFive` est
    /// l'attente des cinq.
    ///
    /// Deux touchers ne suffisaient pas (retour de Pierre, 12 octobre) : le
    /// film choisi dit le genre d'histoire, pas la direction ni le ton.
    enum Step: Equatable {
        case home, style, anchor, refine, tweak, reference, recall, loadingFive, five, daily, conclusion
    }

    /// Ce qu'on a dit d'un des cinq. Un film marqué ne se lance plus : il se
    /// remplace, avec les autres films marqués, en un seul calcul.
    nonisolated enum Mark: Equatable, Codable, Sendable {
        case seen(CineMatchOpinion)
        /// « Pas celui-là ».
        case refused
    }

    private let client: any CineMatchFetching

    private(set) var step: Step = .home
    var situation: CineMatchSituation
    /// Films ou séries : le profil sur lequel le parcours travaille.
    private(set) var format: MediaFormat = .film
    /// La durée retenue pour l'autre format. Une durée de film et une durée
    /// d'épisode ne se mesurent pas pareil : chaque format garde la sienne,
    /// la compagnie et les plateformes restent communes.
    private var parkedDurations: [MediaFormat: CineMatchDuration] = [:]

    // MARK: Le départ

    /// Les styles chargés, par format, et quand. Un format n'emprunte jamais
    /// les styles de l'autre.
    private var styleCache: [MediaFormat: StyleCacheEntry] = [:]
    private(set) var isLoadingStyles = false
    /// Le style touché, le temps que ses films arrivent : sa tuile le dit.
    private(set) var pendingStyle: CineMatchStyle?
    /// Le style des films de départ affichés. `nil` après « Peu importe ».
    private(set) var selectedStyle: CineMatchStyle?
    /// Les six films de départ affichés.
    private(set) var starterPage: CineMatchStarterPage?
    /// « Pas ceux-là » : la page suivante se charge, les six restent en place.
    private(set) var isLoadingStarters = false
    /// Le film de départ des cinq. `nil` après « Peu importe ». Dans « Un
    /// film comme… », le film choisi par recherche, vu ou non.
    private(set) var anchor: CineMatchGalleryFilm?
    /// Les voisins du film de départ et les retouches qui ont un sens pour
    /// lui. `nil` tant qu'ils ne sont pas arrivés.
    private(set) var nearPage: CineMatchNearPage?
    /// Le film de départ touché, le temps que ses voisins arrivent.
    private(set) var isLoadingNear = false
    /// Le second film (« Plutôt du côté de… ? »). `nil` : « Pile comme ».
    private(set) var secondFilm: CineMatchGalleryFilm?
    /// Les facettes cochées (« Tu veux retrouver quoi de Heat ? »), qui
    /// remplacent le second film quand le serveur en propose. Vide : « Un peu
    /// de tout ».
    private(set) var chosenFacets: [CineMatchFacet] = []
    /// La retouche (« Comme Heat, mais… ? »). `nil` : « Pareil ».
    private(set) var chosenTweak: CineMatchTweak?

    /// Ce que les cinq doivent partager avec le film de départ, dans l'un ou
    /// l'autre parcours.
    var askedFacets: [CineMatchFacet] {
        isReferenceRun ? recalledFacets : chosenFacets
    }

    // MARK: « Un film comme… »

    /// Ce qu'on peut vouloir retrouver du film cherché. Vide pendant que la
    /// question arrive, et quand le serveur n'en a pas.
    private(set) var recallFacets: [CineMatchFacet] = []
    private(set) var isLoadingRecall = false
    /// La question n'est pas arrivée : l'écran propose de réessayer, ou de s'en
    /// passer. Elle sautait sans un mot.
    private(set) var recallFailed = false
    /// Les réponses cochées, dans l'ordre de l'écran.
    private(set) var recalledFacets: [CineMatchFacet] = []

    /// Le parcours court : `anchor` vient de la recherche et non de
    /// la galerie, les cinq lui ressemblent avant tout, et « Retour » ramène
    /// à la recherche.
    private(set) var isReferenceRun = false
    /// La recherche de cet écran. Elle vit ici et non dans la vue : au retour
    /// des cinq, la requête et ses résultats sont ceux qu'on a laissés.
    let referenceSearch: CineMatchReferenceSearch
    /// Le clavier s'ouvre à l'arrivée sur la recherche, pas au retour des
    /// cinq, où il couvrirait les résultats qu'on vient retrouver.
    private(set) var referenceOpensKeyboard = true

    /// Les styles du format courant, du plus présent dans la galerie au moins
    /// présent. Vide tant qu'ils n'ont pas été chargés.
    var styleTiles: [CineMatchStyleTile] { styleCache[format]?.tiles ?? [] }

    /// Les six tuiles de l'écran : les styles les plus présents dans la
    /// galerie, parmi ceux qui en ont au moins un film. Une galerie qui n'a
    /// encore aucun film classé les montre tous : le serveur complète alors
    /// chaque style avec ses films les plus connus.
    var mainStyles: [CineMatchStyleTile] {
        let present = styleTiles.filter { $0.count > 0 }
        return present.isEmpty ? styleTiles : Array(present.prefix(Self.mainStyleCount))
    }

    /// Les styles de « Un autre style », dans le même ordre.
    var otherStyles: [CineMatchStyleTile] {
        let main = Set(mainStyles.map(\.style))
        return styleTiles.filter { !main.contains($0.style) }
    }

    // MARK: Résultats

    private(set) var films: [CineMatchFilm] = []
    private(set) var currentIndex = 0
    private(set) var widening: CineMatchWidening?
    /// Les cinq sont loin du titre choisi.
    private(set) var distance: CineMatchDistance?
    /// « Chercher partout » : ces cinq-là, et leurs remplaçants, viennent de
    /// toutes les plateformes. Le réglage de « Ce soir » n'en bouge pas, et la
    /// recherche suivante le retrouve.
    private var searchesEverywhere = false
    private(set) var dailyFilm: CineMatchFilm?
    /// La proposition du jour remplace un film qu'on vient de ranger en
    /// galerie : l'écran le dit, et l'attente parle d'un autre film.
    private(set) var dailyReplacedSeen = false
    private(set) var concludedFilm: CineMatchFilm?
    /// L'heure du lancement : celle qui fixe « fin vers ».
    private(set) var launchedAt: Date?
    /// Non nil : la vue affiche `PlanEmptyState` et « Réessayer ».
    private(set) var errorMessage: String?

    // MARK: Films marqués

    /// Ce qui est arrivé au dernier remplacement des films marqués.
    enum ReplaceOutcome: Equatable {
        /// `count` films remplacés, `dropped` sans remplaçant (et retirés).
        /// `seen` : combien des films partis étaient déjà vus. Eux seuls sont
        /// entrés en galerie, et la phrase le dit.
        case replaced(count: Int, dropped: Int, seen: Int)
        case failed
    }

    /// Les films de la proposition marqués « déjà vu » ou « pas celui-là ».
    /// Marquer ne recalcule rien : on peut en marquer plusieurs, et le calcul
    /// ne part qu'une fois, pour tous (`replaceMarked`).
    private(set) var marks: [Int: Mark] = [:]
    /// Les films arrivés au dernier remplacement.
    private(set) var freshFilmIDs: Set<Int> = []
    private(set) var isReplacing = false
    private(set) var replaceOutcome: ReplaceOutcome?

    /// Les films que le dernier remplacement a écartés pour toujours (« Ne plus
    /// me le proposer »), tant qu'on peut encore revenir dessus.
    struct LastingRefusal: Equatable {
        enum Phase { case offered, sending, undone, failed }
        let films: [CineMatchFilm]
        var phase: Phase = .offered
    }
    private(set) var lastingRefusal: LastingRefusal?
    /// La séance écrite par le serveur pour ces cinq films.
    private var sessionID: String?
    /// Change à chaque nouveau remplacement et à chaque proposition effacée.
    /// « Retour » n'annule pas un remplacement en route : sa réponse,
    /// arrivée après cinq films neufs, s'appliquait à eux.
    private var replaceGeneration = 0
    /// La soirée en cours : un identifiant tiré à chaque départ, envoyé avec
    /// chaque appel. Le serveur y range chaque écran et chaque geste (voir
    /// `journalEvening`) ; c'est ce journal qui permettra au moteur
    /// d'apprendre de ce que les gens font vraiment.
    private(set) var eveningID = CineMatchViewModel.newEveningID()
    private var eveningStartedAt = Date.now

    /// 32 caractères hexadécimaux, sans tiret : le format que le serveur accepte.
    static func newEveningID() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }
    /// Le film de départ et le style des cinq affichés : un remplacement se
    /// calcule sur les mêmes.
    private var fiveAnchorID: Int?
    private var fiveSecondID: Int?
    private var fiveFacets: [String] = []
    private var fiveTweak: CineMatchTweak?
    private var fiveStyle: CineMatchStyle?

    var markedCount: Int { films.filter { marks[$0.id] != nil }.count }

    // MARK: La séance (privé)

    /// Les films de départ montrés depuis qu'on est sur leur écran, toutes
    /// pages confondues. Ils partent comme affiches vues **en quittant
    /// l'écran**, pas à leur arrivée : le serveur repousse en fin d'ordre
    /// les affiches vues ces quatorze derniers jours, et noter la première
    /// page dès son arrivée aurait décalé l'ordre sous « Pas ceux-là ». Dans
    /// un petit style, la page suivante aurait ramené les six mêmes.
    private var visitStarterIDs: [Int] = []
    /// Les films de départ montrés depuis le dernier retour au début du
    /// style. « Pas ceux-là » les envoie : le serveur les écarte des six
    /// suivants. Compter les pages ne suffisait pas : l'ordre du serveur
    /// bouge tant que les fiches du style entrent en cache, et la deuxième
    /// page remontrait des films de la première.
    private var cycleStarterIDs: [Int] = []
    /// L'exposition des cinq, accumulée carte par carte, envoyée par
    /// `flushExposure`.
    private var pendingFiveExposure: [Int] = []

    /// Les synopsis et bandes-annonces déjà déclarés : chacun part une fois
    /// par titre et par soirée.
    private var recordedInterests: Set<String> = []
    /// La requête en cours. `goBack()` et `backToHome()` l'annulent : sa
    /// réponse, si elle arrive quand même, ne touche plus à l'écran.
    private var inflight: Task<Void, Never>?
    private var lastFailedAction: (@MainActor () async -> Void)?

    private static let mainStyleCount = 6
    /// Au-delà, l'écran des styles se recharge : la galerie a pu bouger.
    private static let styleFreshness: Duration = .seconds(600)

    private struct StyleCacheEntry {
        let tiles: [CineMatchStyleTile]
        let loadedAt: ContinuousClock.Instant
    }

    init(
        client: any CineMatchFetching = BackendCineMatchClient(),
        titleClient: any TitleSearching = BackendTitleSearchClient(),
        platformIDs: [String] = []
    ) {
        self.client = client
        self.referenceSearch = CineMatchReferenceSearch(client: titleClient)
        self.situation = CineMatchSituation(platformIDs: platformIDs)
    }

    // MARK: - Accueil

    func updateSituation(_ s: CineMatchSituation) {
        situation = s
    }

    /// Les plateformes des réglages, et ce que « Ce soir » y change : les
    /// plateformes ajoutées et retirées valent pour CinéMatch seulement, comme
    /// la durée ou la compagnie. On garde l'écart et non la liste : une
    /// plateforme cochée plus tard dans les réglages arrive aussi ici.
    private var settingsPlatformIDs: Set<String> = []
    private var addedPlatformIDs: Set<String> = []
    private var removedPlatformIDs: Set<String> = []

    /// Les réglages ont changé, ou viennent d'être lus.
    func useSettingsPlatforms(_ ids: Set<String>) {
        settingsPlatformIDs = ids
        applyPlatforms()
    }

    /// Les plateformes cochées dans « Ce soir ». Les réglages n'en savent rien.
    func choosePlatforms(_ ids: Set<String>) {
        addedPlatformIDs = ids.subtracting(settingsPlatformIDs)
        removedPlatformIDs = settingsPlatformIDs.subtracting(ids)
        applyPlatforms()
    }

    private func applyPlatforms() {
        let ids = settingsPlatformIDs.union(addedPlatformIDs).subtracting(removedPlatformIDs).sorted()
        guard situation.platformIDs != ids else { return }
        situation.platformIDs = ids
    }

    /// L'interrupteur a basculé. Il ne se montre qu'à l'accueil et devant la
    /// Porte, jamais au milieu d'une recherche : la séance en cours, s'il en
    /// reste une, est abandonnée, puisqu'elle ne parlait pas du même profil.
    /// Le format demandé depuis un autre onglet pendant une recherche,
    /// appliqué au retour à l'accueil.
    private var deferredFormat: MediaFormat?

    /// Applique le format tout de suite à l'accueil, plus tard ailleurs.
    func requestFormat(_ newFormat: MediaFormat) {
        if step == .home {
            setFormat(newFormat)
        } else {
            deferredFormat = newFormat == format ? nil : newFormat
        }
    }

    func setFormat(_ newFormat: MediaFormat) {
        deferredFormat = nil
        guard newFormat != format else { return }
        leaveResult()
        recordStarterExposure()
        stopInflight()
        resetSession()
        parkedDurations[format] = situation.duration
        situation.duration = parkedDurations[newFormat] ?? .any
        format = newFormat
        films = []
        currentIndex = 0
        widening = nil
        distance = nil
        dailyFilm = nil
        dailyReplacedSeen = false
        concludedFilm = nil
        pendingFiveExposure = []
        referenceSearch.reset()
        step = .home
    }

    /// Accueil → l'écran des styles. Repart d'une séance vierge.
    func startGuided() async {
        stopInflight()
        resetSession()
        films = []
        currentIndex = 0
        widening = nil
        distance = nil
        concludedFilm = nil
        step = .style
        beginEvening()
        guard !stylesAreFresh else { return }
        // Posé avant la tâche : entre les deux, l'écran des styles se serait
        // cru chargé et vide.
        isLoadingStyles = true
        await perform { [weak self] in await self?.loadStyles() }
    }

    // MARK: - « Un film comme… »

    /// Accueil → la recherche du film de départ. Repart d'une séance vierge.
    func startReference() {
        guard step == .home else { return }
        stopInflight()
        resetSession()
        films = []
        currentIndex = 0
        widening = nil
        distance = nil
        concludedFilm = nil
        // Ici et non au retour à l'accueil : la page y garde ses résultats le
        // temps de son fondu.
        referenceSearch.reset()
        isReferenceRun = true
        step = .reference
        beginEvening()
    }

    /// Un film touché, parmi les résultats ou ses coups de cœur : on demande ce
    /// qu'il faut en retrouver, puis on part chercher les cinq. Les fiches des
    /// séries ne posent pas encore la question.
    func chooseReference(_ film: CineMatchGalleryFilm) async {
        guard step == .reference else { return }
        anchor = film
        referenceOpensKeyboard = false
        recallFacets = []
        recalledFacets = []
        // Tout de suite, sans attendre que la tâche parte : un second toucher
        // lançait sinon un second calcul.
        isLoadingRecall = true
        recallFailed = false
        step = .recall
        await perform { [weak self] in await self?.loadRecall(for: film) }
    }

    /// Une réponse cochée ou décochée.
    func toggleRecall(_ facet: CineMatchFacet) {
        guard step == .recall, recallFacets.contains(facet) else { return }
        let isOn = recalledFacets.contains(facet)
        recalledFacets = recallFacets.filter { $0 == facet ? !isOn : recalledFacets.contains($0) }
    }

    /// « Voir les films » (ou « Voir les séries »), avec les réponses cochées.
    func confirmRecall() async {
        guard step == .recall, !isLoadingRecall, !recalledFacets.isEmpty else { return }
        step = .loadingFive
        await perform { [weak self] in await self?.loadFive() }
    }

    /// « Un peu de tout » : le film entier compte. Vaut aussi pendant que la
    /// question charge : on n'est pas obligé de l'attendre.
    func skipRecall() async {
        guard step == .recall else { return }
        recalledFacets = []
        isLoadingRecall = false
        recallFailed = false
        step = .loadingFive
        await perform { [weak self] in await self?.loadFive() }
    }

    /// « Réessayer », quand la question n'est pas arrivée.
    func retryRecall() async {
        guard step == .recall, recallFailed, let anchor else { return }
        recallFailed = false
        isLoadingRecall = true
        await perform { [weak self] in await self?.loadRecall(for: anchor) }
    }

    private func loadRecall(for film: CineMatchGalleryFilm) async {
        let facets: [CineMatchFacet]
        do {
            facets = try await client.recall(anchorID: film.id, situation: situation,
                                             format: format, evening: eveningID)
        } catch {
            guard !(error is CancellationError), !Task.isCancelled, step == .recall else { return }
            isLoadingRecall = false
            recallFailed = true
            return
        }
        guard !Task.isCancelled, step == .recall else { return }
        isLoadingRecall = false
        guard facets.count >= 2 else {
            await loadFive()
            return
        }
        recallFacets = facets
    }

    /// Le titre cherché n'existe que dans l'autre format : la même recherche,
    /// de l'autre côté. C'est une autre soirée pour le serveur, qui tient les
    /// deux profils à part.
    func searchOtherFormat() {
        guard step == .reference else { return }
        sendEvening(.abandon, step: journalStep)
        deferredFormat = nil
        let other: MediaFormat = format == .film ? .series : .film
        parkedDurations[format] = situation.duration
        situation.duration = parkedDurations[other] ?? .any
        format = other
        anchor = nil
        recallFacets = []
        recalledFacets = []
        eveningID = Self.newEveningID()
        beginEvening()
    }

    // MARK: - Le départ

    /// Un style touché : ses six films arrivent, puis l'écran change.
    func chooseStyle(_ style: CineMatchStyle) async {
        guard step == .style, pendingStyle == nil, !isLoadingStyles, errorMessage == nil else { return }
        pendingStyle = style
        await perform { [weak self] in await self?.loadStarters(style: style, page: 0, shownIDs: []) }
    }

    /// « Pas ceux-là » : les six suivants du même style.
    func moreStarters() async {
        guard step == .anchor, !isLoadingStarters, errorMessage == nil,
              let page = starterPage, page.hasMore
        else { return }
        let shown = cycleStarterIDs
        await perform { [weak self] in
            await self?.loadStarters(style: page.style, page: page.page + 1, shownIDs: shown)
        }
    }

    /// Un film de départ touché : ses voisins arrivent, puis l'écran passe
    /// à « Plutôt du côté de… ? », ou directement à la suite s'il n'y a rien
    /// à y proposer.
    func chooseAnchor(_ film: CineMatchGalleryFilm) async {
        guard step == .anchor, !isLoadingStarters, !isLoadingNear, errorMessage == nil,
              starterPage?.films.contains(where: { $0.id == film.id }) == true
        else { return }
        recordStarterExposure()
        anchor = film
        secondFilm = nil
        chosenFacets = []
        chosenTweak = nil
        nearPage = nil
        await perform { [weak self] in await self?.loadNear(for: film) }
    }

    /// « Plutôt du côté de… ? » : un second film touché.
    func chooseSecond(_ film: CineMatchGalleryFilm) async {
        guard step == .refine, nearPage?.films.contains(where: { $0.id == film.id }) == true else { return }
        secondFilm = film
        await advanceAfterRefine()
    }

    /// « Tu veux retrouver quoi de Heat ? » : une réponse cochée ou décochée.
    /// Plusieurs sont possibles, comme dans « Un film comme… ».
    func toggleFacet(_ facet: CineMatchFacet) {
        guard step == .refine, let facets = nearPage?.facets, facets.contains(facet) else { return }
        let isOn = chosenFacets.contains(facet)
        chosenFacets = facets.filter { $0 == facet ? !isOn : chosenFacets.contains($0) }
    }

    /// « Continuer », avec les réponses cochées.
    func confirmFacets() async {
        guard step == .refine, !chosenFacets.isEmpty else { return }
        secondFilm = nil
        await advanceAfterRefine()
    }

    /// « Un peu de tout » : le film entier compte.
    func skipFacets() async {
        guard step == .refine, nearPage?.asksFacets == true else { return }
        chosenFacets = []
        secondFilm = nil
        await advanceAfterRefine()
    }

    /// « Pile comme Heat » : pas de second film.
    func skipSecond() async {
        guard step == .refine else { return }
        secondFilm = nil
        await advanceAfterRefine()
    }

    /// « Comme Heat, mais… ? » : une retouche, ou `nil` pour « Pareil ».
    func chooseTweak(_ tweak: CineMatchTweak?) async {
        guard step == .tweak else { return }
        if let tweak, nearPage?.tweaks.contains(tweak) != true { return }
        chosenTweak = tweak
        await perform { [weak self] in await self?.loadFive() }
    }

    /// Un écran entre le film de départ et la retouche : ses facettes, ou
    /// assez de voisins pour que choisir parmi eux veuille dire quelque chose.
    private var hasNearFilms: Bool {
        nearPage?.asksFacets == true || (nearPage?.films.count ?? 0) >= 2
    }
    private var hasTweaks: Bool { !(nearPage?.tweaks.isEmpty ?? true) }

    private func advanceAfterAnchor() async {
        if hasNearFilms {
            step = .refine
        } else if hasTweaks {
            step = .tweak
        } else {
            await loadFive()
        }
    }

    private func advanceAfterRefine() async {
        if hasTweaks {
            step = .tweak
        } else {
            await perform { [weak self] in await self?.loadFive() }
        }
    }

    /// « Peu importe, propose-moi » : pas de film de départ, les cinq
    /// viennent des coups de cœur et de la réception des films.
    func chooseAnyStyle() async {
        guard step == .style, pendingStyle == nil, errorMessage == nil else { return }
        anchor = nil
        secondFilm = nil
        chosenFacets = []
        chosenTweak = nil
        nearPage = nil
        selectedStyle = nil
        await perform { [weak self] in await self?.loadFive() }
    }

    /// « Retour » : une marche en arrière, jusqu'au dernier écran où l'on a
    /// répondu. Des cinq à la retouche, de la retouche au second film, du
    /// second film aux films de départ, puis aux styles et à l'accueil. Dans
    /// « Un film comme… », des cinq à la question, à la recherche, puis à
    /// l'accueil. Ce
    /// qu'on retrouve est ce qu'on avait laissé, sans nouveau chargement.
    func goBack() {
        switch step {
        case .loadingFive, .five:
            stopInflight()
            flushExposureInBackground()
            clearFive()
            errorMessage = nil
            lastFailedAction = nil
            chosenTweak = nil
            if isReferenceRun {
                // `anchor` reste : c'est la ligne à retrouver dans la liste.
                // Le prochain film touché le remplace. Les réponses cochées
                // restent aussi, pour en changer une.
                step = recallFacets.isEmpty ? .reference : .recall
            } else if anchor == nil {
                showStyles()
            } else if hasTweaks {
                step = .tweak
            } else if hasNearFilms {
                secondFilm = nil
                step = .refine
            } else {
                leaveRefinement()
            }
        case .tweak:
            errorMessage = nil
            lastFailedAction = nil
            chosenTweak = nil
            if hasNearFilms {
                // Les réponses cochées restent, pour en changer une.
                secondFilm = nil
                step = .refine
            } else {
                leaveRefinement()
            }
        case .refine:
            errorMessage = nil
            lastFailedAction = nil
            leaveRefinement()
        case .recall:
            stopInflight()
            recallFacets = []
            recalledFacets = []
            recallFailed = false
            step = .reference
        case .anchor:
            recordStarterExposure()
            stopInflight()
            errorMessage = nil
            lastFailedAction = nil
            starterPage = nil
            selectedStyle = nil
            cycleStarterIDs = []
            showStyles()
        case .style, .reference, .home, .daily, .conclusion:
            backToHome()
        }
    }

    /// Retour aux films de départ : le film touché ne l'est plus.
    private func leaveRefinement() {
        stopInflight()
        anchor = nil
        secondFilm = nil
        chosenFacets = []
        chosenTweak = nil
        nearPage = nil
        if starterPage != nil {
            step = .anchor
        } else {
            showStyles()
        }
    }

    /// L'écran des styles. Une soirée retrouvée après une fermeture de l'app
    /// n'en a chargé aucun : on les demande.
    private func showStyles() {
        step = .style
        guard styleTiles.isEmpty, !isLoadingStyles else { return }
        isLoadingStyles = true
        inflight = Task { [weak self] in await self?.loadStyles() }
    }

    // MARK: - Résultats

    func showCard(at index: Int) {
        guard films.indices.contains(index) else { return }
        currentIndex = index
        queueFiveExposure(films[index].id)
        saveEvening()
    }

    /// Accueil → la proposition du jour. `.daily` sans film et sans erreur :
    /// le chargement.
    func openDaily() async {
        guard step == .home else { return }
        stopInflight()
        dailyFilm = nil
        dailyReplacedSeen = false
        concludedFilm = nil
        errorMessage = nil
        lastFailedAction = nil
        eveningID = Self.newEveningID()
        step = .daily
        beginEvening()
        await perform { [weak self] in await self?.loadDaily() }
    }

    /// Le lancement part au serveur sans être attendu ; la vue ouvre l'URL.
    /// `addedSeason` : la vue vient de ranger la saison 1 dans la watchlist.
    func start(_ film: CineMatchFilm, addedSeason: Bool = false) {
        let client = client
        let format = format
        let evening = eveningID
        eveningClosed = true
        sendLaunch { try? await client.recordLaunch(tmdbID: film.id, format: format, evening: evening) }
        concludedFilm = film
        launchAddedSeason = addedSeason
        launchedAt = .now
        step = .conclusion
        flushExposureInBackground()
        saveEvening()
    }

    /// La saison 1 est entrée dans la watchlist par ce lancement, et non avant.
    private var launchAddedSeason = false

    /// Le dernier envoi d'un lancement ou de son retrait, dans l'ordre : retiré
    /// avant d'être arrivé, un lancement resterait noté.
    private var launchSending: Task<Void, Never>?

    private func sendLaunch(_ send: @escaping () async -> Void) {
        let previous = launchSending
        launchSending = Task {
            await previous?.value
            await send()
        }
    }

    /// Vrai quand le film lancé vient des cinq : les autres sont encore là. La
    /// proposition du jour n'en a pas d'autre à montrer.
    var canChooseAnother: Bool {
        guard step == .conclusion, let concludedFilm else { return false }
        return films.count > 1 && films.contains { $0.id == concludedFilm.id }
    }

    /// « Choisir un autre film » : la soirée reprend sur les cinq, au film
    /// qu'on vient de quitter. Rend ce film et dit si sa saison 1 est à sortir
    /// de la watchlist ; la vue retire ce que le lancement avait posé.
    func chooseAnother() -> (film: CineMatchFilm, addedSeason: Bool)? {
        guard canChooseAnother, let film = concludedFilm else { return nil }
        let client = client
        let format = format
        let evening = eveningID
        sendLaunch { try? await client.recordUnlaunch(tmdbID: film.id, format: format, evening: evening) }
        leaveResult()
        let addedSeason = launchAddedSeason
        concludedFilm = nil
        launchedAt = nil
        launchAddedSeason = false
        eveningClosed = false
        currentIndex = films.firstIndex { $0.id == film.id } ?? 0
        step = .five
        saveEvening()
        return (film, addedSeason)
    }

    // MARK: - Films marqués

    func markSeen(_ film: CineMatchFilm, opinion: CineMatchOpinion) {
        guard step == .five, films.contains(where: { $0.id == film.id }) else { return }
        marks[film.id] = .seen(opinion)
        clearReplaceOutcome()
        saveEvening()
    }

    /// « Pas celui-là », avec sa raison en un toucher. Le refus part au serveur
    /// tout de suite, sans être attendu : il compte même si l'on ne remplace
    /// rien. Le remplacement qui suit porte la raison lui aussi, et remplace
    /// les films gardés qu'elle écarte.
    func markRefused(_ film: CineMatchFilm, reason: CineMatchRefusalReason?) {
        guard step == .five, films.contains(where: { $0.id == film.id }) else { return }
        marks[film.id] = .refused
        refusalReasons[film.id] = reason
        clearReplaceOutcome()
        saveEvening()
        let client = client
        let format = format
        let evening = eveningID
        sendRefusal {
            try? await client.recordPass(tmdbID: film.id, reason: reason, format: format, evening: evening)
        }
    }

    /// « À voir plus tard » : la vue a rangé le film et sa watchlist le
    /// montre ; le serveur l'apprend sans être attendu. `evening` est celle du
    /// toucher : l'écriture a pu finir après le retour à l'accueil.
    func recordLater(_ film: CineMatchFilm, evening: String) {
        let client = client
        let format: MediaFormat = film.isSeries ? .series : .film
        Task { try? await client.recordLater(tmdbID: film.id, format: format, evening: evening) }
    }

    /// Un synopsis ouvert ou une bande-annonce lancée, sur l'un des cinq. La
    /// proposition du jour n'est pas comptée.
    func recordInterest(_ interest: CineMatchInterest, in film: CineMatchFilm) {
        guard step == .five else { return }
        let evening = eveningID
        guard recordedInterests.insert("\(evening) \(film.id) \(interest.rawValue)").inserted else { return }
        let client = client
        let format = format
        Task { try? await client.recordInterest(interest, tmdbID: film.id, format: format, evening: evening) }
    }

    /// « Je le garde, en fait » : un refus est retiré au serveur aussi, sinon
    /// sa raison filtrerait encore la soirée.
    func unmark(_ film: CineMatchFilm) {
        let wasRefused = marks[film.id] == .refused
        marks[film.id] = nil
        refusalReasons[film.id] = nil
        clearReplaceOutcome()
        saveEvening()
        guard wasRefused else { return }
        let client = client
        let format = format
        let evening = eveningID
        sendRefusal { try? await client.recordUnpass(tmdbID: film.id, format: format, evening: evening) }
    }

    /// « Annuler », après un remplacement : les films écartés pour toujours
    /// pourront revenir. Les remplaçants restent. L'écran attend la réponse du
    /// serveur avant de le dire.
    func undoLastingRefusal() async {
        guard let refusal = lastingRefusal, refusal.phase == .offered || refusal.phase == .failed else { return }
        lastingRefusal?.phase = .sending
        let format = format
        let evening = eveningID
        // Le refus lui-même a pu ne pas être encore parti.
        await refusalSending?.value
        var undone = true
        for film in refusal.films {
            do {
                try await client.recordUnpass(tmdbID: film.id, format: format, evening: evening)
            } catch {
                undone = false
            }
        }
        guard lastingRefusal?.films == refusal.films else { return }
        lastingRefusal?.phase = undone ? .undone : .failed
    }

    private func clearReplaceOutcome() {
        replaceOutcome = nil
        lastingRefusal = nil
    }

    /// La raison de chaque film écarté, tant qu'il n'est pas remplacé.
    private var refusalReasons: [Int: CineMatchRefusalReason] = [:]
    /// Le dernier envoi d'un refus ou de son retrait.
    private var refusalSending: Task<Void, Never>?

    /// Les refus et leurs retraits partent l'un après l'autre : « Je le garde,
    /// en fait », arrivé avant le refus qu'il annule, l'aurait laissé en place.
    private func sendRefusal(_ send: @escaping () async -> Void) {
        let previous = refusalSending
        refusalSending = Task {
            await previous?.value
            await send()
        }
    }

    /// « Aucun de ces films ne me tente » : cinq films montrés, aucun lancé. La soirée le
    /// dit au journal, puis on revient à l'accueil.
    func nothingAppeals() {
        guard step == .five else { return }
        sendEvening(.nothing, step: "five")
        eveningClosed = true
        backToHome()
    }

    /// Une soirée commencée n'est close que par un film lancé ou « Rien ne
    /// me tente » ; sinon, la quitter est un abandon.
    private var eveningStarted = false
    private var eveningClosed = false

    private func sendEvening(_ event: CineMatchEveningEvent, step: String?) {
        let client = client
        let format = format
        let evening = eveningID
        Task { try? await client.recordEvening(event, step: step, format: format, evening: evening) }
    }

    /// Le nom d'écran que le journal garde pour un abandon.
    private var journalStep: String {
        switch step {
        case .home: "home"
        case .style: "style"
        case .anchor: "anchor"
        case .refine: "refine"
        case .tweak: "tweak"
        case .reference: "reference"
        case .recall: "recall"
        case .loadingFive: "loading"
        case .five: "five"
        case .daily: "daily"
        case .conclusion: "conclusion"
        }
    }

    /// Le début d'une soirée, une fois par soirée. La proposition du jour passe
    /// aussi par ici : son nom d'écran part avec, pour que les chiffres ne la
    /// comptent pas comme une soirée.
    private func beginEvening() {
        eveningStarted = true
        eveningClosed = false
        eveningStartedAt = .now
        sendEvening(.start, step: step == .daily ? journalStep : nil)
    }

    /// Un seul calcul pour tous les films marqués. Les autres gardent leur
    /// place : on ne perd pas ce qu'on a déjà regardé. Chaque film marqué cède
    /// la sienne à un remplaçant, dans l'ordre ; s'il en manque, la place
    /// disparaît plutôt que de garder un film qu'on a déjà vu ou écarté.
    func replaceMarked() async {
        guard step == .five, !isReplacing else { return }
        let marked = films.filter { marks[$0.id] != nil }
        guard !marked.isEmpty else { return }
        let keepIDs = films.filter { marks[$0.id] == nil }.map(\.id)
        let refusedIDs = marked.filter { marks[$0.id] == .refused }.map(\.id)
        let seenIDs = marked.filter { marks[$0.id] != .refused }.map(\.id)

        replaceGeneration += 1
        let generation = replaceGeneration
        isReplacing = true
        clearReplaceOutcome()
        defer {
            if replaceGeneration == generation { isReplacing = false }
        }
        do {
            let response = try await client.picks(
                situation: fiveSituation, anchorID: fiveAnchorID, secondID: fiveSecondID, facets: fiveFacets,
                tweak: fiveTweak, style: fiveStyle, likesAnchor: isReferenceRun, format: format,
                replacing: CineMatchReplacement(
                    sessionID: sessionID, keepIDs: keepIDs, seenIDs: seenIDs, refusedIDs: refusedIDs,
                    reasons: refusalReasons.filter { refusedIDs.contains($0.key) }
                ),
                evening: eveningID
            )
            guard !Task.isCancelled, step == .five, replaceGeneration == generation else { return }
            // Les films gardés qu'un refus motivé écarte cèdent leur place eux
            // aussi : « Trop long » ne laisse pas un film plus long encore. Les
            // films marqués sont servis d'abord, et un film gardé ne part que
            // si un autre prend sa place : personne n'a demandé à le perdre.
            let markedIDs = marked.map(\.id)
            let leaving = markedIDs + response.dropped.filter(keepIDs.contains)
            let spares = response.films.filter { !keepIDs.contains($0.id) && !markedIDs.contains($0.id) }
            let replacements = Dictionary(zip(leaving, spares), uniquingKeysWith: { first, _ in first })
            let arrived = Set(replacements.values.map(\.id))
            let next = films.compactMap { film in
                replacements[film.id] ?? (markedIDs.contains(film.id) ? nil : film)
            }
            // Plus rien à proposer : on garde la proposition et ses marques,
            // l'écran le dit.
            guard !next.isEmpty else {
                replaceOutcome = .replaced(count: 0, dropped: marked.count, seen: seenIDs.count)
                return
            }
            let firstArrival = next.firstIndex { arrived.contains($0.id) }
            let forGood = marked.filter { marks[$0.id] == .refused && refusalReasons[$0.id] == .taste }
            films = next
            // Un remplaçant venu d'une autre plateforme ou d'une autre durée
            // arrivait sans un mot.
            if let wider = response.widening, !arrived.isEmpty {
                widening = CineMatchWidening(
                    duration: wider.duration || widening?.duration == true,
                    platforms: wider.platforms || widening?.platforms == true
                )
            }
            lastingRefusal = forGood.isEmpty ? nil : LastingRefusal(films: forGood)
            marks = [:]
            refusalReasons = [:]
            freshFilmIDs = arrived
            replaceOutcome = .replaced(
                count: arrived.count, dropped: max(0, marked.count - arrived.count), seen: seenIDs.count
            )
            currentIndex = firstArrival ?? min(currentIndex, next.count - 1)
            queueFiveExposure(films[currentIndex].id)
            saveEvening()
        } catch {
            if error is CancellationError || Task.isCancelled { return }
            guard replaceGeneration == generation else { return }
            replaceOutcome = .failed
        }
    }

    /// Conclusion, proposition du jour, erreur ou « Annuler » → accueil.
    func backToHome() {
        if eveningStarted, !eveningClosed, step != .home {
            sendEvening(.abandon, step: journalStep)
        }
        eveningStarted = false
        if step == .anchor { recordStarterExposure() }
        leaveResult()
        stopInflight()
        // Avant la remise à zéro : l'exposition appartient à la soirée qui
        // s'achève, pas à celle qui commence.
        flushExposureInBackground()
        resetSession()
        step = .home
        if let deferredFormat {
            setFormat(deferredFormat)
        }
    }

    /// Rejoue la dernière requête en échec.
    func retry() async {
        guard let action = lastFailedAction else { return }
        lastFailedAction = nil
        // Chaque chargement efface le message en partant. L'effacer ici
        // montrait, une image durant, l'écran d'avant sans attente.
        await perform(action)
    }

    /// Envoie l'exposition des cinq accumulée. Le tampon est vidé avant
    /// l'envoi : deux appels rapprochés n'écrivent pas deux fois.
    func flushExposure() async {
        guard !pendingFiveExposure.isEmpty else { return }
        let ids = pendingFiveExposure
        pendingFiveExposure = []
        try? await client.recordExposure(kind: .five, tmdbIDs: ids, format: format, evening: eveningID)
    }

    // MARK: - Chargements

    private var stylesAreFresh: Bool {
        guard let entry = styleCache[format] else { return false }
        return entry.loadedAt.duration(to: .now) < Self.styleFreshness
    }

    private func loadStyles() async {
        isLoadingStyles = true
        errorMessage = nil
        let format = format
        do {
            let tiles = try await client.styles(format: format, evening: eveningID)
            guard !Task.isCancelled else { return }
            isLoadingStyles = false
            styleCache[format] = StyleCacheEntry(tiles: tiles, loadedAt: .now)
        } catch {
            isLoadingStyles = false
            fail(error) { [weak self] in await self?.loadStyles() }
        }
    }

    private func loadStarters(style: CineMatchStyle, page: Int, shownIDs: [Int]) async {
        isLoadingStarters = true
        // Au « Réessayer », la tuile touchée tourne de nouveau.
        if step == .style { pendingStyle = style }
        errorMessage = nil
        do {
            let result = try await client.starters(style: style, page: page, shownIDs: shownIDs, format: format,
                                                   evening: eveningID)
            guard !Task.isCancelled else { return }
            isLoadingStarters = false
            pendingStyle = nil
            selectedStyle = style
            starterPage = result
            let ids = result.films.map(\.id)
            for id in ids where !visitStarterIDs.contains(id) {
                visitStarterIDs.append(id)
            }
            cycleStarterIDs = shownIDs.isEmpty || result.restarted ? ids : cycleStarterIDs + ids
            step = .anchor
        } catch {
            isLoadingStarters = false
            pendingStyle = nil
            fail(error) { [weak self] in await self?.loadStarters(style: style, page: page, shownIDs: shownIDs) }
        }
    }

    /// Les voisins du film de départ. Ils décident des deux écrans suivants.
    private func loadNear(for film: CineMatchGalleryFilm) async {
        isLoadingNear = true
        errorMessage = nil
        do {
            let page = try await client.near(anchorID: film.id, format: format, evening: eveningID)
            guard !Task.isCancelled else { return }
            isLoadingNear = false
            nearPage = page
            await advanceAfterAnchor()
        } catch {
            isLoadingNear = false
            fail(error) { [weak self] in await self?.loadNear(for: film) }
        }
    }

    /// La soirée telle qu'on la demande pour les cinq.
    private var fiveSituation: CineMatchSituation {
        guard searchesEverywhere else { return situation }
        var wide = situation
        wide.platformIDs = []
        wide.includesRentals = false
        return wide
    }

    /// « Chercher partout » : la même demande, sans les plateformes.
    func searchEverywhere() async {
        guard step == .five, !isReplacing, distance?.elsewhere == true else { return }
        flushExposureInBackground()
        searchesEverywhere = true
        // Ici et non dans la tâche : un second toucher ne relance rien.
        step = .loadingFive
        await perform { [weak self] in await self?.loadFive() }
    }

    private func loadFive() async {
        let anchorID = anchor?.id
        let secondID = anchor == nil ? nil : secondFilm?.id
        let facets = anchor == nil ? [] : askedFacets.map(\.key)
        let tweak = anchor == nil ? nil : chosenTweak
        let style = anchor == nil ? nil : selectedStyle
        step = .loadingFive
        errorMessage = nil
        do {
            let response = try await client.picks(
                situation: fiveSituation, anchorID: anchorID, secondID: secondID, facets: facets,
                tweak: tweak, style: style, likesAnchor: isReferenceRun, format: format,
                replacing: nil, evening: eveningID
            )
            guard !Task.isCancelled else { return }
            guard !response.films.isEmpty else {
                fail(CineMatchClientError.noCandidates(for: format)) { [weak self] in await self?.loadFive() }
                return
            }
            films = response.films
            sessionID = response.sessionID
            fiveAnchorID = anchorID
            fiveSecondID = secondID
            fiveFacets = facets
            fiveTweak = tweak
            fiveStyle = style
            marks = [:]
            refusalReasons = [:]
            freshFilmIDs = []
            clearReplaceOutcome()
            widening = response.widening
            distance = response.distance
            currentIndex = 0
            pendingFiveExposure = []
            step = .five
            // La première carte est à l'écran dès l'arrivée ; les suivantes
            // passent par `showCard`.
            queueFiveExposure(response.films[0].id)
            saveEvening()
        } catch {
            fail(error) { [weak self] in await self?.loadFive() }
        }
    }

    /// « Je l'ai déjà vu » sur la proposition du jour : la vue l'a rangé en
    /// galerie, on en tire une autre. Le serveur l'écarte de lui-même, sans
    /// attendre que la galerie le montre.
    func replaceSeenDaily(_ film: CineMatchFilm) async {
        guard step == .daily, dailyFilm?.id == film.id else { return }
        dailyFilm = nil
        dailyReplacedSeen = true
        await perform { [weak self] in await self?.loadDaily(replacingSeen: film.id) }
    }

    private func loadDaily(replacingSeen seenID: Int? = nil) async {
        errorMessage = nil
        do {
            let film = try await client.daily(situation: situation, format: format,
                                              replacingSeen: seenID, evening: eveningID)
            guard !Task.isCancelled else { return }
            guard let film else {
                fail(CineMatchClientError.noCandidates(for: format)) { [weak self] in
                    await self?.loadDaily(replacingSeen: seenID)
                }
                return
            }
            dailyFilm = film
            let client = client
            let format = format
            let evening = eveningID
            Task { try? await client.recordExposure(kind: .daily, tmdbIDs: [film.id], format: format, evening: evening) }
        } catch {
            fail(error) { [weak self] in await self?.loadDaily(replacingSeen: seenID) }
        }
    }

    // MARK: - La soirée, d'une ouverture de l'app à l'autre

    private func saveEvening() {
        guard step == .five || step == .conclusion else { return }
        CineMatchEveningStore.save(CineMatchSavedEvening(
            startedAt: eveningStartedAt, eveningID: eveningID, format: format.rawValue, situation: situation,
            addedPlatformIDs: addedPlatformIDs, removedPlatformIDs: removedPlatformIDs,
            films: films, currentIndex: currentIndex, marks: marks, refusalReasons: refusalReasons,
            widening: widening, sessionID: sessionID, isReferenceRun: isReferenceRun,
            anchor: anchor, secondFilm: secondFilm, facets: askedFacets, tweak: chosenTweak, style: fiveStyle,
            concludedFilm: concludedFilm, launchedAt: launchedAt, launchAddedSeason: launchAddedSeason,
            distance: distance, searchesEverywhere: searchesEverywhere
        ))
    }

    /// L'app s'ouvre ou revient au premier plan. Une soirée d'hier s'efface ;
    /// celle de ce soir, perdue quand iOS a fermé l'app, revient.
    func resumeEvening(now: Date = .now) {
        guard step == .home else {
            if !CineMatchEveningStore.isSameEvening(eveningStartedAt, now) { backToHome() }
            return
        }
        guard let saved = CineMatchEveningStore.load(now: now),
              let savedFormat = MediaFormat(rawValue: saved.format),
              saved.concludedFilm != nil || !saved.films.isEmpty
        else { return }
        format = savedFormat
        situation = saved.situation
        addedPlatformIDs = saved.addedPlatformIDs
        removedPlatformIDs = saved.removedPlatformIDs
        eveningID = saved.eveningID
        eveningStartedAt = saved.startedAt
        eveningStarted = true
        eveningClosed = saved.concludedFilm != nil
        films = saved.films
        currentIndex = min(max(0, saved.currentIndex), max(0, saved.films.count - 1))
        marks = saved.marks
        refusalReasons = saved.refusalReasons
        widening = saved.widening
        distance = saved.distance
        searchesEverywhere = saved.searchesEverywhere ?? false
        sessionID = saved.sessionID
        isReferenceRun = saved.isReferenceRun
        referenceOpensKeyboard = false
        anchor = saved.anchor
        secondFilm = saved.secondFilm
        if isReferenceRun { recalledFacets = saved.facets } else { chosenFacets = saved.facets }
        chosenTweak = saved.tweak
        fiveAnchorID = saved.anchor?.id
        fiveSecondID = saved.secondFilm?.id
        fiveFacets = saved.facets.map(\.key)
        fiveTweak = saved.tweak
        fiveStyle = saved.style
        concludedFilm = saved.concludedFilm
        launchedAt = saved.launchedAt
        launchAddedSeason = saved.launchAddedSeason ?? false
        step = saved.concludedFilm == nil ? .five : .conclusion
    }

    // MARK: - Mécanique

    /// Lance le travail dans une tâche gardée, pour que `goBack()` puisse
    /// l'interrompre, et l'attend : l'appelant reste `async` jusqu'au bout.
    private func perform(_ work: @escaping @MainActor () async -> Void) async {
        inflight?.cancel()
        let task = Task { await work() }
        inflight = task
        await task.value
    }

    private func stopInflight() {
        inflight?.cancel()
        inflight = nil
        isLoadingStyles = false
        isLoadingStarters = false
        isLoadingNear = false
        isLoadingRecall = false
        pendingStyle = nil
    }

    /// L'échec vient de la soirée, pas du réseau : réessayer n'y changerait
    /// rien, seul un réglage de « Ce soir » le peut.
    private(set) var failureIsNoCandidates = false

    private func fail(_ error: Error, retry: @escaping @MainActor () async -> Void) {
        if error is CancellationError || Task.isCancelled { return }
        lastFailedAction = retry
        if let known = error as? CineMatchClientError {
            failureIsNoCandidates = true
            errorMessage = known.errorDescription
        } else {
            failureIsNoCandidates = false
            // Le code HTTP et le corps de la réponse servent au rapport de bug,
            // pas à l'écran, où ils poussaient « Réessayer » hors de vue.
            // Une coupure réseau se dit à part : elle se règle chez soi, pas
            // en attendant.
            errorMessage = Self.isNetworkFailure(error)
                ? String(localized: "Connexion trop lente ou coupée. Vérifie ton réseau, puis réessaie.", bundle: .app)
                : String(localized: "Un souci de notre côté. Réessaie dans un instant.", bundle: .app)
        }
    }

    /// La requête n'a pas atteint le serveur : hors ligne, délai dépassé.
    private static func isNetworkFailure(_ error: Error) -> Bool {
        if error is URLError { return true }
        if let clientError = error as? RecommendationClientError, case .transport = clientError {
            return true
        }
        return false
    }

    /// Le résultat de la soirée vit tant que l'app vit : changer d'onglet ou
    /// passer en arrière-plan le garde, et l'activité de l'écran verrouillé
    /// avec lui. Il ne part que sur un geste qui remet CinéMatch à zéro ;
    /// l'activité du film lancé part alors aussi, au lieu de rester « En
    /// cours » des heures après. Lancer un autre film la remplace de lui-même.
    private func leaveResult() {
        guard step == .conclusion else { return }
        CineMatchLiveActivity.endAll()
    }

    private func resetSession() {
        eveningID = Self.newEveningID()
        pendingStyle = nil
        selectedStyle = nil
        starterPage = nil
        isLoadingStarters = false
        anchor = nil
        nearPage = nil
        isLoadingNear = false
        secondFilm = nil
        chosenFacets = []
        chosenTweak = nil
        visitStarterIDs = []
        cycleStarterIDs = []
        isReferenceRun = false
        recallFacets = []
        recalledFacets = []
        recallFailed = false
        referenceOpensKeyboard = true
        errorMessage = nil
        lastFailedAction = nil
        clearFive()
    }

    /// Les cinq et leurs marques. Les films eux-mêmes restent, le temps du
    /// fondu de sortie.
    private func clearFive() {
        CineMatchEveningStore.clear()
        launchedAt = nil
        launchAddedSeason = false
        marks = [:]
        refusalReasons = [:]
        freshFilmIDs = []
        clearReplaceOutcome()
        isReplacing = false
        replaceGeneration += 1
        sessionID = nil
        searchesEverywhere = false
        fiveAnchorID = nil
        fiveSecondID = nil
        fiveFacets = []
        fiveTweak = nil
        fiveStyle = nil
    }

    private func queueFiveExposure(_ id: Int) {
        guard !pendingFiveExposure.contains(id) else { return }
        pendingFiveExposure.append(id)
    }

    /// Les films de départ vus pendant la visite de leur écran partent comme
    /// affiches vues, sans être attendus. Voir `visitStarterIDs`.
    private func recordStarterExposure() {
        guard !visitStarterIDs.isEmpty else { return }
        let ids = visitStarterIDs
        visitStarterIDs = []
        let client = client
        let format = format
        let evening = eveningID
        Task { try? await client.recordExposure(kind: .poster, tmdbIDs: ids, format: format, evening: evening) }
    }

    /// Le tampon et la soirée sont pris tout de suite : la tâche part après
    /// la remise à zéro qui suit souvent, et elle doit écrire dans la soirée
    /// qui s'achève.
    private func flushExposureInBackground() {
        guard !pendingFiveExposure.isEmpty else { return }
        let ids = pendingFiveExposure
        pendingFiveExposure = []
        let client = client
        let format = format
        let evening = eveningID
        Task { try? await client.recordExposure(kind: .five, tmdbIDs: ids, format: format, evening: evening) }
    }
}
