//
//  PersonSheet.swift
//  Cinechill_iOS
//

import SwiftUI

/// La filmographie d'un acteur, ouverte d'un tap sur son portrait dans le
/// casting d'une fiche.
///
/// Trois décisions tiennent le dessin :
///
/// - **Une feuille, pas une page de plus dans la pile.** On vient d'une fiche
///   et on veut y revenir : la feuille se baisse du doigt et rend la fiche
///   telle qu'on l'a laissée. Elle porte sa propre pile, si bien qu'un film
///   de la liste s'ouvre dedans, avec sa fiche entière.
/// - **Ranger sans ouvrir.** Chaque film porte « À voir » et « Vu », dans le
///   dessin des puces de l'app : l'aplat d'encre dit où il est déjà. Un film
///   pas encore sorti n'a que « À voir ». Retirer un film, ou le faire passer
///   de la galerie à la watchlist, reste à sa fiche : c'est là que le cœur
///   est demandé avant de partir.
/// - **Les séries s'ouvrent.** On range des saisons, jamais des séries : une
///   ligne de série mène à sa page, où chaque saison se range.
///
/// L'écriture est celle de toute l'app (`LibraryStore.setStatus`) : pas de
/// mise à jour optimiste, le faisceau tourne dans la puce jusqu'à ce que
/// Firestore ait répondu.
struct PersonSheet: View {
    let person: CastPerson

    @EnvironmentObject private var libraryStore: LibraryStore

    @State private var filmography: PersonFilmography?
    @State private var isLoading = true
    @State private var failed = false
    @State private var format: MediaFormat = .film

    private let client = PersonClient()

    var body: some View {
        NavigationStack {
            ZStack {
                Ink.ground.ignoresSafeArea()

                VStack(spacing: 0) {
                    PlanHeader(person.name, leading: .close)
                        .padding(.top, 14)

                    if isLoading {
                        loadingState
                    } else if failed || filmography == nil {
                        failureState
                    } else if let filmography, filmography.films.isEmpty, filmography.series.isEmpty {
                        emptyState
                    } else if let filmography {
                        content(filmography)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .presentationDragIndicator(.visible)
        .task { await load() }
    }

    // MARK: - Contenu

    private func content(_ filmography: PersonFilmography) -> some View {
        let credits = format == .film ? filmography.films : filmography.series

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                identity(filmography)
                    .padding(.horizontal, Metrics.margin)
                    .padding(.top, 20)
                    .padding(.bottom, 16)

                if format == .series {
                    Text("Ouvre une série pour ranger ses saisons.", bundle: .app)
                        .planFont(12.5)
                        .foregroundStyle(Ink.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Metrics.margin)
                        .padding(.bottom, 12)
                }

                PlanEdge().padding(.horizontal, Metrics.margin)

                ForEach(credits) { credit in
                    PersonCreditRow(credit: credit)
                    PlanEdge().padding(.horizontal, Metrics.margin)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// Le portrait, et le choix entre films et séries quand il y a les deux.
    /// Une puce seule ne choisit rien : elle devient un libellé.
    private func identity(_ filmography: PersonFilmography) -> some View {
        HStack(spacing: 14) {
            Group {
                if let url = filmography.profileURL {
                    PosterImageView(url: url)
                } else {
                    Ink.ground3
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Ink.rule, lineWidth: 1))
            .accessibilityHidden(true)

            if !filmography.films.isEmpty, !filmography.series.isEmpty {
                HStack(spacing: 6) {
                    formatChip(.film, count: filmography.films.count)
                    formatChip(.series, count: filmography.series.count)
                }
            } else {
                Text(countLabel(filmography))
                    .planLabel()
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink2)
            }

            Spacer(minLength: 0)
        }
    }

    private func formatChip(_ option: MediaFormat, count: Int) -> some View {
        PlanChip(title: "\(option.label) \(count)", isOn: format == option) {
            guard format != option else { return }
            format = option
        }
    }

    private func countLabel(_ filmography: PersonFilmography) -> String {
        filmography.films.isEmpty
            ? String(localized: "\(filmography.series.count) séries", bundle: .app)
            : String(localized: "\(filmography.films.count) films", bundle: .app)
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

    private var failureState: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            PlanEmptyState(
                icon: .salle,
                title: String(localized: "Impossible de charger ses films", bundle: .app),
                message: String(localized: "Vérifie ta connexion, puis réessaie.", bundle: .app),
                actionTitle: String(localized: "Réessayer", bundle: .app),
                action: { Task { await load() } }
            )
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            PlanEmptyState(
                icon: .salle,
                title: String(localized: "Aucun rôle trouvé", bundle: .app),
                message: String(localized: "On ne trouve aucun film ni aucune série où \(person.name) a joué.", bundle: .app)
            )
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
    }

    // MARK: - Chargement

    private func load() async {
        isLoading = true
        failed = false
        defer { isLoading = false }
        do {
            let loaded = try await client.filmography(id: person.id)
            filmography = loaded
            // Une filmographie sans film s'ouvre sur ses séries.
            format = loaded.films.isEmpty ? .series : .film
        } catch is CancellationError {
            return
        } catch {
            failed = true
        }
    }
}

// MARK: - Une ligne

/// Un rôle : l'affiche, le titre, l'année et le personnage. Le tap ouvre la
/// fiche ; les puces, à droite, rangent le film sans l'ouvrir.
private struct PersonCreditRow: View {
    let credit: PersonCredit

    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var item: MediaItem { credit.item }

    var body: some View {
        // Aux tailles d'accessibilité, les puces passent sous le titre : à
        // côté, elles ne lui laissaient que quelques lettres par ligne.
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                link
                if item.mediaType == .movie {
                    actions.padding(.leading, Metrics.margin + 40 + 12)
                }
            }
            .padding(.bottom, 10)
        } else {
            HStack(spacing: 8) {
                link
                if item.mediaType == .movie {
                    actions.padding(.trailing, Metrics.margin)
                }
            }
        }
    }

    private var link: some View {
        NavigationLink(destination: ItemDetailView(item: item)) {
            HStack(spacing: 12) {
                PosterTile(posterPath: item.posterPath, title: item.title, width: 40)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .planFont(13.5, weight: .medium)
                        .foregroundStyle(Ink.ink)
                        // Trois lignes : sur un iPhone SE, les deux puces ne
                        // laissent au titre qu'une centaine de points.
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)

                    Text(verbatim: subtitle)
                        .planFont(11)
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink2)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(.leading, Metrics.margin)
            .padding(.trailing, item.mediaType == .movie ? 0 : Metrics.margin)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
        .accessibilityAddTraits(.isButton)
    }

    /// « 2010 · Anna ». L'année inconnue garde son tiret seul, la convention
    /// des valeurs absentes.
    private var subtitle: String {
        guard let character = credit.character else { return item.displayYear }
        return "\(item.displayYear) · \(character)"
    }

    /// L'année inconnue se tait : VoiceOver lisait « tiret ».
    private var accessibilityText: String {
        var parts = [item.title]
        if (item.releaseDate?.count ?? 0) >= 4 { parts.append(item.displayYear) }
        if let character = credit.character { parts.append(character) }
        return parts.joined(separator: ", ")
    }

    // MARK: - Les puces

    private var status: LibraryStore.MediaStatus {
        if libraryStore.isInGallery(item) { return .seen }
        if libraryStore.isInWatchlist(item) { return .toWatch }
        return .none
    }

    /// Un film vu n'affiche que « Vu » : le remettre à voir se fait depuis sa
    /// fiche, qui demande avant d'emporter le cœur. Un film pas encore sorti
    /// n'affiche que « À voir ».
    private var actions: some View {
        let pending = libraryStore.pendingStatus(for: item)
        let isWaiting = pending != nil

        return HStack(spacing: 6) {
            if status != .seen {
                CreditChip(
                    title: String(localized: "À voir", bundle: .app),
                    isOn: status == .toWatch,
                    isWaiting: pending == .toWatch
                ) {
                    libraryStore.addToWatchlist(item)
                }
                .disabled(isWaiting)
            }
            if credit.isReleased || status == .seen {
                CreditChip(
                    title: String(localized: "Vu", bundle: .app),
                    isOn: status == .seen,
                    isWaiting: pending == .seen
                ) {
                    libraryStore.addToGallery(item)
                }
                .disabled(isWaiting)
            }
        }
        .fixedSize()
    }
}

/// La puce de `PlanChip`, avec l'attente en plus : le faisceau prend la place
/// du mot sans changer la largeur, pour que la ligne ne bouge pas. Une puce
/// allumée dit un état acquis, et ne se retape pas.
private struct CreditChip: View {
    let title: String
    let isOn: Bool
    let isWaiting: Bool
    let action: () -> Void

    var body: some View {
        Button {
            // VoiceOver active une puce allumée malgré `allowsHitTesting`.
            guard !isOn else { return }
            action()
        } label: {
            Text(title)
                .planFont(12.5, weight: isOn ? .semibold : .regular)
                .lineLimit(1)
                .opacity(isWaiting ? 0 : 1)
                .overlay {
                    if isWaiting {
                        CinechillSpinner(size: 12, tint: isOn ? .onPaper : .brand)
                    }
                }
                .foregroundStyle(isOn ? Ink.ground : Ink.ink2)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .fill(Ink.ink)
                    } else {
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .strokeBorder(Ink.ruleSet, lineWidth: 1)
                    }
                }
                // Même agrandissement de la cible que `PlanChip` : la boîte
                // dessinée ne fait que 31 pt de haut.
                .padding(.vertical, 7)
                .contentShape(Rectangle())
                .padding(.vertical, -7)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.96))
        .allowsHitTesting(!isOn)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
        .accessibilityValue(isWaiting ? String(localized: "Enregistrement…", bundle: .app) : "")
    }
}
