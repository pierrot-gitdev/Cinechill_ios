//
//  SagaSheet.swift
//  Cinechill_iOS
//

import SwiftUI

/// La feuille de saga — ce qui se passe juste après un « vu » sur un premier
/// opus.
///
/// **C'est la pièce qui fait gagner le plus de temps de toute l'application.**
/// Un balayage à droite range un film ; celui-ci peut en ranger huit. Quelqu'un
/// qui a vu le premier Harry Potter a presque toujours vu les sept autres, et
/// les lui demander un par un coûte sept cartes pour une information qu'il
/// donne en un tap.
///
/// Trois décisions tiennent le dessin :
///
/// - **Rien n'est coché d'avance.** L'app n'écrit jamais ce que personne n'a
///   dit. Le cas majoritaire — tout vu — est servi par l'action principale,
///   pas par des cases pré-remplies qu'il faudrait décocher.
/// - **Ne pas cocher n'est pas répondre.** Ne pas cocher, c'est souvent ne pas
///   avoir pris le temps : les non-cochés restent comme ils sont, et la feuille
///   le dit. Seul « Je n'en ai vu aucun » écrit des « pas vu ».
/// - **La sélection se dit à l'encre, l'acquis à la lumière.** Une case cochée
///   prend l'aplat d'encre du système ; le point de lumière reste aux opus déjà
///   en galerie, et à eux seuls.
/// - **Elle ne parle pas une langue à elle.** Un « vu » posé ici est le même
///   événement qu'un balayage à droite : la feuille envoie des décisions de
///   deck, et c'est tout.
struct SagaSheet: View {
    let offer: SagaOffer
    let onClose: () -> Void

    @EnvironmentObject private var libraryStore: LibraryStore

    @State private var saga: Saga?
    @State private var selection: Set<String> = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    /// Les hauteurs mesurées de l'en-tête, de la liste et du plancher : la
    /// feuille prend la hauteur de ce qu'elle montre.
    @State private var headerHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0
    @State private var floorHeight: CGFloat = 0
    @State private var bottomInset: CGFloat = 0

    private let client: any SagaFetching = BackendSagaClient()
    private let tvClient = TVClient()
    private let recorder: any SwipeFeedFetching = BackendSwipeFeedClient()

    private var isSeries: Bool {
        if case .series = offer.source { return true }
        return false
    }

    /// La liste du deck : les autres films d'un réalisateur, ou des films
    /// proches. Elle n'est pas une saga, mais elle se coche pareil.
    private var picks: DeckSheetOffer? {
        if case .picks(let picks) = offer.source { return picks }
        return nil
    }

    var body: some View {
        ZStack {
            PlanGround().ignoresSafeArea()

            VStack(spacing: 0) {
                // Pas de croix : la feuille se baisse du doigt, et ses deux
                // actions la referment. Un pas sous la poignée, que l'en-tête
                // ne touchait presque pas.
                PlanHeader(headerTitle, leading: .none)
                    .padding(.top, 14)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }

                if isLoading {
                    loadingState
                } else if let errorMessage, saga == nil {
                    failureState(errorMessage)
                } else if selectable.isEmpty {
                    completeState
                } else {
                    content
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        // La hauteur de la liste, jusqu'au plein écran au-delà duquel elle
        // défile. À mi-hauteur fixe, la liste était dessinée pour le grand
        // format : sa dernière ligne restait sous le bas de l'écran, hors
        // d'atteinte du défilement.
        .presentationDetents([fittedDetent])
        .presentationDragIndicator(.visible)
        .task { await load() }
    }

    /// Une hauteur au-delà de l'écran est ramenée par iOS au plein format.
    private var fittedDetent: PresentationDetent {
        guard listHeight > 0 else { return .medium }
        return .height(headerHeight + listHeight + floorHeight + bottomInset)
    }

    private var headerTitle: String {
        if let picks {
            if picks.kind == .director, let name = picks.name { return name }
            return String(localized: "Dans la même veine", bundle: .app)
        }
        return saga?.displayName ?? (isSeries ? offer.title : String(localized: "La saga", bundle: .app))
    }

    // MARK: - Les opus

    /// Les autres opus, celui qu'on vient de ranger retiré : il est déjà dit
    /// dans la phrase d'en-tête, et une ligne cochée d'office qu'on ne peut pas
    /// décocher n'apprend rien.
    private var others: [SagaPart] {
        (saga?.parts ?? []).filter { $0.libraryID != offer.originID }
    }

    /// Ce qui est déjà en galerie : montré, mais pas à cocher. Par identifiant
    /// de bibliothèque, jamais par `tmdbId` seul.
    private var ownedIDs: Set<String> {
        Set(libraryStore.galleryItems.map(\.id))
    }

    private var selectable: [SagaPart] {
        others.filter { !ownedIDs.contains($0.libraryID) }
    }

    // MARK: - Contenu

    private var content: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(introduction)
                        .planFont(14)
                        .foregroundStyle(Ink.ink2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Metrics.margin)
                        .padding(.bottom, 18)

                    ForEach(others) { part in
                        row(part)
                        PlanEdge().padding(.horizontal, Metrics.margin)
                    }

                    if let errorMessage {
                        HStack(alignment: .top, spacing: 11) {
                            PlanLight(tint: Ink.warn).padding(.top, 6)
                            Text(errorMessage)
                                .planFont(12.5)
                                .foregroundStyle(Ink.warn)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Metrics.margin)
                        .padding(.top, 18)
                    }
                }
                .padding(.top, 20)
                .padding(.bottom, 20)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)

            floor
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { floorHeight = $0 }
        }
    }

    private var introduction: String {
        if let picks, picks.kind == .director, let name = picks.name {
            return String(localized: "\(name) a aussi réalisé ces films. Coche ceux que tu as vus, on les range dans ta galerie.", bundle: .app)
        }
        // L'avis donné dans le geste vaut pour la série : la phrase le dit
        // avant qu'on coche.
        if isSeries, offer.loved {
            return String(localized: "Tu as adoré la saison 1. Coche les autres saisons que tu as vues : elles iront dans ta galerie, en coup de cœur elles aussi.", bundle: .app)
        }
        return isSeries
            ? String(localized: "Tu as vu la saison 1. Coche les autres saisons que tu as vues, on les range dans ta galerie.", bundle: .app)
            : String(localized: "Tu as vu « \(offer.title) ». Coche ceux que tu as vus aussi, on les range dans ta galerie.", bundle: .app)
    }

    private func row(_ part: SagaPart) -> some View {
        let isOwned = ownedIDs.contains(part.libraryID)
        let isOn = selection.contains(part.libraryID)

        return Button {
            guard !isOwned, !isSaving else { return }
            // Pas de vibration à la coche : la mosaïque n'en a pas, et une
            // liste de huit lignes en jouerait huit.
            withAnimation(Metrics.shift) {
                if isOn {
                    selection.remove(part.libraryID)
                } else {
                    selection.insert(part.libraryID)
                }
            }
        } label: {
            HStack(spacing: 12) {
                PosterTile(
                    posterPath: part.posterPath,
                    title: part.title,
                    width: 40
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(part.title)
                        .planFont(15, weight: isOn ? .semibold : .regular)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text(verbatim: part.displayYear)
                        .planFont(12.5)
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink2)
                }

                Spacer(minLength: 8)

                mark(isOwned: isOwned, isOn: isOn)
                    .frame(width: 22, height: 22)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 9)
            // Le fond levé double le point : à 6 pt, le signe seul ne porte pas
            // une case à cocher, et c'est le remplissage qui doit se lire d'un
            // coup d'œil sur une liste de huit lignes.
            .background(isOn ? Ink.ground2 : .clear)
            .contentShape(Rectangle())
            .opacity(isOwned ? 0.45 : 1)
        }
        // `.plain` ne répondait pas à l'appui : la ligne se resserre à peine,
        // juste assez pour sentir qu'elle est prise.
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .disabled(isOwned || isSaving)
        // L'année inconnue se tait : VoiceOver lisait « tiret ».
        .accessibilityLabel(Text(verbatim: (part.releaseDate?.count ?? 0) >= 4
                                 ? "\(part.title), \(part.displayYear)" : part.title))
        .accessibilityValue(
            isOwned
                ? String(localized: "Déjà dans ta galerie", bundle: .app)
                : (isOn ? String(localized: "Coché", bundle: .app) : "")
        )
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    /// Ce qui est déjà en galerie porte le point de lumière, le seul signe
    /// d'« acquis ». Une case, elle, se coche à l'encre : le système dit qu'une
    /// sélection se dit à l'encre, et le point de lumière ne s'allume pas plus
    /// de deux fois par écran. Vide ou pleine, la case garde sa taille.
    @ViewBuilder
    private func mark(isOwned: Bool, isOn: Bool) -> some View {
        if isOwned {
            PlanLight()
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(isOn ? Ink.ink : .clear)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .strokeBorder(isOn ? Ink.ink : Ink.ink3, lineWidth: 1)
                if isOn {
                    SagaCheckGlyph()
                        .stroke(Ink.ground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .padding(3)
                }
            }
            .frame(width: 14, height: 14)
        }
    }

    // MARK: - Le plancher

    private var floor: some View {
        VStack(spacing: 4) {
            PlanEdge().padding(.bottom, 12)

            PlanButton(
                title: primaryTitle,
                loadingTitle: String(localized: "Enregistrement…", bundle: .app),
                isLoading: isSaving,
                isEnabled: !selectable.isEmpty,
                height: Metrics.control
            ) {
                let ticked = selection.isEmpty ? selectable :
                    selectable.filter { selection.contains($0.libraryID) }
                // Ce qui n'est pas coché n'est pas écrit : ne pas cocher n'est
                // pas répondre.
                submit(seen: ticked, skipped: [])
            }

            // Le seul effet de la validation, dit avant qu'on valide.
            if !selection.isEmpty {
                Text(isSeries
                     ? String(localized: "On ne touche pas à celles que tu ne coches pas.", bundle: .app)
                     : String(localized: "On ne touche pas à ceux que tu ne coches pas.", bundle: .app))
                    .planFont(11.5)
                    // `ink3` ne descend pas sous 13 pt.
                    .foregroundStyle(Ink.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                    .transition(.opacity)
            }

            // Toujours à sa place, pour que le bas de la feuille ne bouge pas
            // pendant qu'on coche.
            Button {
                if isSeries {
                    onClose()
                } else {
                    submit(seen: [], skipped: selectable)
                }
            } label: {
                Text(isSeries
                     ? String(localized: "Je n'ai vu que la première", bundle: .app)
                     : String(localized: "Je n'en ai vu aucun", bundle: .app))
                    .planFont(13, weight: .medium)
                    .foregroundStyle(Ink.ink2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle())
            .disabled(isSaving)
            .opacity(isSaving ? 0.4 : 1)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 8)
    }

    /// Le libellé dit toujours ce qui va être écrit, et rien d'autre.
    private var primaryTitle: String {
        let ticked = selection.intersection(Set(selectable.map(\.libraryID))).count
        if ticked == 0 {
            if selectable.count == 1 {
                return isSeries
                    ? String(localized: "Je l'ai vue aussi", bundle: .app)
                    : String(localized: "Je l'ai vu aussi", bundle: .app)
            }
            return String(localized: "J'ai vu les \(selectable.count)", bundle: .app)
        }
        if isSeries {
            return ticked == 1
                ? String(localized: "Ajouter 1 saison", bundle: .app)
                : String(localized: "Ajouter \(ticked) saisons", bundle: .app)
        }
        return ticked == 1
            ? String(localized: "Ajouter 1 film", bundle: .app)
            : String(localized: "Ajouter \(ticked) films", bundle: .app)
    }

    // MARK: - États

    private var loadingState: some View {
        VStack(spacing: 14) {
            CinechillSpinner(size: 26)
            Text("Chargement…", bundle: .app)
                .planFont(12.5)
                .foregroundStyle(Ink.ink3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func failureState(_ message: String) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            PlanEmptyState(
                icon: .salle,
                title: isSeries
                    ? String(localized: "Impossible de charger les saisons", bundle: .app)
                    : String(localized: "Impossible de charger la saga", bundle: .app),
                message: message,
                // Hors ligne un instant, on peut réessayer sans perdre la
                // feuille : elle ne se rouvre pas d'elle-même.
                actionTitle: String(localized: "Réessayer", bundle: .app),
                action: { Task { await load() } },
                secondaryTitle: String(localized: "Fermer", bundle: .app),
                secondaryAction: onClose
            )
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
    }

    /// Toute la saga est déjà rangée. Ce n'est pas un état vide : c'est une
    /// bonne nouvelle, et la dire évite de se demander pourquoi la feuille
    /// s'est ouverte.
    private var completeState: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            PlanEmptyState(
                icon: .hall,
                title: picks != nil
                    ? String(localized: "Tu les as tous", bundle: .app)
                    : isSeries
                    ? String(localized: "Tu as toutes ses saisons", bundle: .app)
                    : String(localized: "Tu as toute la saga", bundle: .app),
                message: picks != nil
                    ? String(localized: "Ils sont tous dans ta galerie.", bundle: .app)
                    : isSeries
                    ? String(localized: "Elles sont toutes dans ta galerie.", bundle: .app)
                    : String(localized: "Elle est entière dans ta galerie.", bundle: .app),
                actionTitle: String(localized: "Fermer", bundle: .app),
                action: onClose
            )
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
    }

    // MARK: - Chargement et écriture

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        if let preloaded = offer.preloaded {
            saga = preloaded
            return
        }
        do {
            switch offer.source {
            case .collection(let id):
                saga = try await client.saga(id: id)
            case .series(let id):
                saga = Self.sagaOfSeasons(try await tvClient.series(id: id))
            case .picks(let picks):
                saga = Saga(id: 0, name: picks.name ?? "", parts: picks.cards.map(SagaPart.init(card:)))
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    /// Les deux issues partent dans le même appel : « j'ai vu ceux-là » et « pas
    /// les autres » sont une seule phrase, et elles doivent être écrites
    /// ensemble ou pas du tout.
    private func submit(seen: [SagaPart], skipped: [SagaPart]) {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil

        // Une liste du deck n'est pas une saga : « je n'en ai vu aucun » n'y
        // vaut qu'un demi-« pas vu », appris par le serveur sans rien écarter.
        // Ce n'est pas la suite d'un film qu'on vient de voir, on a pu passer
        // à côté de l'un d'eux en lisant vite.
        let isPicks = picks != nil
        let decisions = seen.map {
            PendingSwipe(card: card(for: $0), decision: .seen, loved: offer.loved, via: isPicks ? .sheet : .saga)
        } + skipped.map {
            PendingSwipe(card: card(for: $0), decision: .skipped, via: isPicks ? .sheet : .saga, soft: isPicks)
        }

        Task {
            do {
                // `recordSwipes` plafonne le nombre de décisions par appel :
                // une saga de plus de quarante opus n'existe pas, mais le
                // découpage ne coûte rien et ne mentira jamais.
                for chunk in decisions.chunked(into: 40) {
                    try await recorder.record(chunk)
                }
                if !seen.isEmpty { Haptics.success() }
                isSaving = false
                onClose()
            } catch {
                isSaving = false
                errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription
            }
        }
    }

    /// La carte d'origine d'une ligne quand la liste vient du deck : elle porte
    /// ce que le serveur a dit du film en la servant, et le journal le relit.
    private func card(for part: SagaPart) -> SwipeCard {
        picks?.cards.first(where: { $0.id == part.libraryID }) ?? part.swipeCard
    }

    /// Une série est une saga de saisons : ses saisons sorties, chacune comme
    /// un opus.
    static func sagaOfSeasons(_ series: TVSeriesDetail) -> Saga {
        Saga(
            id: series.id,
            name: series.name,
            parts: series.seasons.filter(\.isReleased).map { season in
                SagaPart(
                    tmdbId: series.id,
                    title: String(localized: "Saison \(season.number)", bundle: .app),
                    posterPath: season.posterPath ?? series.posterPath,
                    overview: nil,
                    voteAverage: season.voteAverage,
                    voteCount: nil,
                    genreIds: series.genreIds,
                    releaseDate: season.airDate,
                    season: season.number,
                    seriesName: series.name
                )
            }
        )
    }
}

/// D'où vient la feuille : la saga d'un film, ou les saisons d'une série.
enum SagaSource: Hashable {
    case collection(Int)
    case series(Int)
    /// Une liste servie par le deck après un « vu » : réalisateur ou films
    /// proches.
    case picks(DeckSheetOffer)
}

/// Ce qu'il faut pour ouvrir la feuille, et qui sert de déclencheur à
/// `sheet(item:)`.
struct SagaOffer: Identifiable, Equatable {
    let source: SagaSource
    /// L'identifiant de bibliothèque de ce qui vient d'être rangé
    /// (`movie-671`, `tv-1399-s1`). Il est acquis même si la bibliothèque ne
    /// le sait pas encore : le deck envoie ses décisions par paquets, et la
    /// feuille s'ouvre bien avant que Firestore ait rendu la main.
    let originID: String
    /// Le titre du film rangé, ou le nom de la série.
    let title: String
    /// « J'ai adoré », dit de la série dans Découvrir : le cœur va aux
    /// saisons cochées, pas à la seule première. Une saga de films n'en
    /// hérite pas, on n'adore pas huit Harry Potter pour en avoir adoré un.
    var loved = false
    /// La saga déjà chargée par `prepared(excluding:)` : la feuille s'ouvre
    /// sur elle sans second chargement.
    var preloaded: Saga? = nil

    var id: String {
        switch source {
        case .collection(let id): "collection-\(id)"
        case .series(let id): "series-\(id)"
        case .picks(let picks): "picks-\(picks.kind.rawValue)-\(originID)"
        }
    }
}


/// La coche, dans l'écriture de la famille d'icônes. Partagée avec les
/// mosaïques du deck.
struct SagaCheckGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}

extension SagaOffer {
    /// L'offre prête à s'ouvrir, ou `nil` s'il n'y a rien à proposer.
    ///
    /// La feuille s'ouvrait dès que TMDB annonçait une saga de deux films ou
    /// plus, avant de la charger. Quand les autres opus n'étaient pas sortis,
    /// ou déjà tous en galerie, elle s'ouvrait pour dire « Tu as toute la
    /// saga » sans rien montrer. Elle se charge donc d'abord, et ne s'ouvre
    /// que s'il reste un opus à cocher. Une panne réseau vaut « rien à
    /// proposer » : la question ne vaut pas un message d'erreur.
    func prepared(excluding libraryIDs: Set<String>) async -> SagaOffer? {
        let saga: Saga
        do {
            switch source {
            case .collection(let id):
                saga = try await BackendSagaClient().saga(id: id)
            case .series(let id):
                saga = SagaSheet.sagaOfSeasons(try await TVClient().series(id: id))
            case .picks:
                return self
            }
        } catch {
            return nil
        }
        let excluded = libraryIDs.union([originID])
        guard saga.parts.contains(where: { !excluded.contains($0.libraryID) }) else { return nil }
        var ready = self
        ready.preloaded = saga
        return ready
    }
}
