//
//  CineMatchReferenceView.swift
//  Cinechill_iOS
//

import Combine
import SwiftUI

/// « Un film comme… ? » : on cherche un film, on le touche, et les cinq qui lui
/// ressemblent arrivent.
///
/// C'est le chemin de celui qui a déjà un titre en tête (« un film un peu comme
/// Prisoners ») : le parcours guidé part des films de la galerie, celui-ci de
/// n'importe quel film, vu ou non. Une seule question, donc pas de numéro.
///
/// Avant de taper, ses coups de cœur les plus récents sont là : le film auquel
/// on veut ressembler en est souvent un.
struct CineMatchReferenceView: View {
    let viewModel: CineMatchViewModel

    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(DoorStore.self) private var doorStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(MediaFormat.storageKey) private var formatRaw = MediaFormat.film.rawValue

    /// Le film touché. Il s'allume avant qu'on parte, comme dans
    /// `CineMatchStartView`, et plus aucun autre ne se prend.
    @State private var pressedFilmID: Int?
    @State private var isKeyboardUp = false

    private static let idleCount = 6

    private var format: MediaFormat { viewModel.format }
    private var isSeries: Bool { format == .series }
    private var search: CineMatchReferenceSearch { viewModel.referenceSearch }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CineMatchPageHeader(
                backTitle: String(localized: "Annuler", bundle: .app),
                onBack: leave
            ) { EmptyView() }
                .padding(.horizontal, Metrics.margin)

            if typeSize.isAccessibilitySize {
                // Au texte agrandi, le titre et le champ rempliraient l'écran
                // au-dessus du clavier : tout défile ensemble.
                scroll {
                    intro
                    content
                }
            } else {
                intro
                    .padding(.horizontal, Metrics.margin)
                scroll { content }
            }
        }
        .padding(.top, 4)
        .wideColumn(720)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PlanGround(tone: .cineMatch))
        .onChange(of: search.query) { _, _ in search.queryChanged() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardUp = false
        }
    }

    private var intro: some View {
        @Bindable var search = viewModel.referenceSearch

        return VStack(alignment: .leading, spacing: 0) {
            CineMatchQuestionTitle(text: isSeries
                ? String(localized: "Une série comme… ?", bundle: .app)
                : String(localized: "Un film comme… ?", bundle: .app))
            CineMatchActionLine(text: isSeries
                ? String(localized: "Cherche une série, on t'en trouve cinq qui lui ressemblent.", bundle: .app)
                : String(localized: "Cherche un film, on t'en trouve cinq qui lui ressemblent.", bundle: .app))
            HallSearchField(
                placeholder: String(localized: "Chercher un titre", bundle: .app),
                text: $search.query,
                isBusy: search.isSearching,
                focusesOnAppear: viewModel.referenceOpensKeyboard
            )
            .padding(.top, 14)
        }
    }

    /// La liste garde la marge à l'intérieur : le cadre du film pris déborde de
    /// quelques points, et la vue défilante le rognerait.
    private func scroll<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0, content: content)
                    .padding(.horizontal, Metrics.margin)
                    .padding(.bottom, Metrics.margin)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.immediately)
            .onAppear {
                // Au retour des cinq, la ligne touchée est de nouveau à l'écran.
                guard !viewModel.referenceOpensKeyboard, let last = viewModel.anchor else { return }
                reader.scrollTo(last.id)
            }
        }
    }

    // MARK: - Sous le champ

    @ViewBuilder
    private var content: some View {
        if search.isQueryTooShort {
            idle
        } else if let message = search.errorMessage {
            PlanEmptyState(
                icon: .chercher,
                title: String(localized: "Recherche indisponible", bundle: .app),
                message: message,
                actionTitle: String(localized: "Réessayer", bundle: .app),
                action: { search.search() }
            )
            .padding(.top, 28)
        } else if search.foundNothing(for: format) {
            nothingFound
        } else {
            ForEach(search.results(for: format)) { item in
                resultRow(item)
                    .id(item.tmdbId)
            }
            .padding(.top, 6)
        }
    }

    private var otherFormat: MediaFormat { isSeries ? .film : .series }
    /// Le titre existe, mais dans l'autre format : « Dark » cherché parmi les
    /// films.
    private var isInOtherFormat: Bool { !search.results(for: otherFormat).isEmpty }

    private var nothingFound: some View {
        let title = isSeries
            ? String(localized: "Aucune série à ce nom.", bundle: .app)
            : String(localized: "Aucun film à ce nom.", bundle: .app)
        let detail = nothingFoundDetail

        return VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .planFont(14, weight: .medium)
                    .foregroundStyle(Ink.ink)
                Text(detail)
                    .planFont(13.5)
                    .foregroundStyle(Ink.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)

            if canSearchOtherFormat {
                Button(action: searchOtherFormat) {
                    Text(isSeries
                         ? String(localized: "Chercher parmi les films", bundle: .app)
                         : String(localized: "Chercher parmi les séries", bundle: .app))
                        .planFont(14, weight: .semibold)
                        .foregroundStyle(Ink.ink)
                        .padding(.trailing, 18)
                        .frame(minHeight: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.97))
            }
        }
        .padding(.top, 18)
        // Le champ garde la main pendant la frappe : sans annonce, VoiceOver
        // ne dit pas que la recherche est finie.
        .onAppear { AccessibilityNotification.Announcement(title + " " + detail).post() }
    }

    /// Chaque format a sa Porte : fermée, on ne cherche pas derrière.
    private var canSearchOtherFormat: Bool {
        isInOtherFormat && doorStore.door(for: otherFormat).unlocked
    }

    private var nothingFoundDetail: String {
        guard isInOtherFormat else {
            return String(localized: "Vérifie l'orthographe ou essaie le titre original.", bundle: .app)
        }
        return switch (isSeries, canSearchOtherFormat) {
        case (false, true): String(localized: "On a trouvé une série.", bundle: .app)
        case (true, true): String(localized: "On a trouvé un film.", bundle: .app)
        case (false, false):
            String(localized: "On a trouvé une série, mais CinéMatch n'est pas encore ouvert pour les séries.", bundle: .app)
        case (true, false):
            String(localized: "On a trouvé un film, mais CinéMatch n'est pas encore ouvert pour les films.", bundle: .app)
        }
    }

    /// La recherche reste, l'interrupteur Films · Séries suit.
    private func searchOtherFormat() {
        viewModel.searchOtherFormat()
        formatRaw = viewModel.format.rawValue
    }

    private func resultRow(_ item: MediaItem) -> some View {
        let isPressed = pressedFilmID == item.tmdbId
        let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)

        return Button {
            choose(Self.film(from: item))
        } label: {
            SearchTitleRow(
                item: item,
                inGallery: libraryStore.isInGallery(item),
                inWatchlist: libraryStore.isInWatchlist(item)
            )
            // Le même signe que l'affiche prise : un cadre, et le point.
            .overlay {
                if isPressed {
                    shape
                        .strokeBorder(Ink.ink, lineWidth: 1.5)
                        .padding(.horizontal, -8)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isPressed { PlanLight().padding(.top, 8) }
            }
            .animation(.easeOut(duration: 0.12), value: isPressed)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.985))
        .disabled(pressedFilmID != nil && !isPressed)
        .accessibilityAddTraits(isPressed ? [.isSelected] : [])
    }

    // MARK: - Avant de taper

    /// Ses films, pour choisir sans taper. Une galerie vide ne montre rien : le
    /// champ suffit.
    @ViewBuilder
    private var idle: some View {
        let shelf = shelf
        if !shelf.films.isEmpty {
            Text(shelf.title)
                .planLabel()
                .foregroundStyle(Ink.ink2)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 18)

            let columns = Array(
                repeating: GridItem(.flexible(), spacing: Metrics.gutter, alignment: .top),
                count: typeSize.isAccessibilitySize ? 2 : 3
            )
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(shelf.films) { film in
                    CineMatchPosterTile(film: film, isPressed: pressedFilmID == film.id) {
                        choose(film)
                    }
                    .disabled(pressedFilmID != nil && pressedFilmID != film.id)
                }
            }
            .padding(.top, 12)
        }
    }

    /// Les coups de cœur, le dernier posé d'abord. Sans aucun cœur, les derniers
    /// films vus, moins ceux qu'on a dit ne pas avoir aimés. Une série n'y est
    /// qu'une fois, quel que soit le nombre de ses saisons.
    private var shelf: (title: String, films: [CineMatchGalleryFilm]) {
        let entries = isSeries ? libraryStore.gallerySeasons : libraryStore.galleryFilms
        let loved = entries
            .filter(\.isLoved)
            .sorted { ($0.lovedAt ?? .distantPast) > ($1.lovedAt ?? .distantPast) }
        let chosen = loved.isEmpty ? entries.filter { !$0.isDisliked } : loved

        var seen: Set<Int> = []
        let films = chosen
            .filter { seen.insert($0.tmdbId).inserted }
            .prefix(Self.idleCount)
            .map { Self.film(from: $0.mediaItem) }

        let title: String
        if !loved.isEmpty {
            title = String(localized: "Tes coups de cœur", bundle: .app)
        } else if isSeries {
            title = String(localized: "Tes dernières séries vues", bundle: .app)
        } else {
            title = String(localized: "Tes derniers films vus", bundle: .app)
        }
        return (title, Array(films))
    }

    // MARK: - Les gestes

    private static func film(from item: MediaItem) -> CineMatchGalleryFilm {
        CineMatchGalleryFilm(
            id: item.tmdbId,
            title: item.title,
            posterPath: item.posterPath,
            releaseDate: item.releaseDate,
            genreIDs: item.genreIds
        )
    }

    private func choose(_ film: CineMatchGalleryFilm) {
        guard pressedFilmID == nil else { return }
        pressedFilmID = film.id
        dismissKeyboard()
        Task {
            // Le temps de voir le film pris, puis on part.
            try? await Task.sleep(for: .milliseconds(150))
            await viewModel.chooseReference(film)
            // Le modèle a refusé le geste : le film ne reste pas pris.
            if viewModel.step == .reference { pressedFilmID = nil }
        }
    }

    /// Le clavier descend d'abord : il réduit la hauteur de tout l'onglet, et
    /// le salon de l'accueil se redessinait à chaque image de sa descente.
    private func leave() {
        guard isKeyboardUp else {
            viewModel.goBack()
            return
        }
        dismissKeyboard()
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard viewModel.step == .reference else { return }
            viewModel.goBack()
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
