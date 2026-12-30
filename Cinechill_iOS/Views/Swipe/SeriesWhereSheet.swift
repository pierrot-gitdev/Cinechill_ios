//
//  SeriesWhereSheet.swift
//  Cinechill_iOS
//

import SwiftUI

/// Une série balayée à droite, en attente de la réponse « Tu en es où ? ».
struct SeriesQuestion: Identifiable, Equatable {
    let card: SwipeCard
    /// L'avis donné dans le geste : il vaut pour les saisons vues.
    let answer: SwipeAnswer

    var id: String { card.id }
}

/// « Tu en es où ? » — ce qu'une série demande et qu'un film ne demande pas.
///
/// Une série se regarde sur des saisons : on peut l'avoir finie, être dedans ou
/// l'avoir lâchée. Aucun état nouveau n'en sort : les saisons vues vont en
/// galerie, la saison regardée en watchlist avec son épisode.
///
/// Rien n'est écrit avant la réponse. Baisser la feuille rend la carte au deck.
///
/// Les coins ronds suivent la carte, exception voulue au rayon de
/// l'application.
struct SeriesWhereSheet: View {
    let question: SeriesQuestion
    /// Les décisions parties au serveur.
    let onSaved: ([PendingSwipe]) -> Void

    private enum Page { case choice, watching, stopped }

    private static let radius: CGFloat = 16

    private let tvClient = TVClient()
    private let recorder: any SwipeFeedFetching = BackendSwipeFeedClient()

    @State private var seasons: [TVSeasonListing] = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var page = Page.choice
    /// La saison regardée, ou la dernière finie. Zéro : aucune de finie.
    @State private var selected: Int?
    @State private var episode = 1
    @State private var height: CGFloat = 360

    private var card: SwipeCard { question.card }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header

                if isLoading {
                    CinechillSpinner(size: 30)
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else if seasons.isEmpty {
                    failure
                } else {
                    switch page {
                    case .choice: choices
                    case .watching: watching
                    case .stopped: stopped
                    }
                }

                if let errorMessage, !seasons.isEmpty {
                    Text(errorMessage)
                        .planFont(13)
                        .foregroundStyle(Ink.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 30)
            .padding(.bottom, 16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Ink.ground3)
        .presentationCornerRadius(SwipeCardView.radius)
        .interactiveDismissDisabled(isSaving)
        .task { await load() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if page != .choice {
                Button {
                    show(.choice)
                } label: {
                    Image(systemName: "chevron.left")
                        .planFont(16, weight: .semibold)
                        .foregroundStyle(Ink.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.9))
                .disabled(isSaving)
                .accessibilityLabel(String(localized: "Retour", bundle: .app))
            } else {
                PosterTile(posterPath: card.posterPath, title: card.title, width: 48)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(card.title)
                    .planFont(13)
                    .foregroundStyle(Ink.ink2)
                    .lineLimit(2)
                Text("Tu en es où ?", bundle: .app)
                    .planTitle(24)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    private var failure: some View {
        VStack(spacing: 14) {
            Text(errorMessage ?? String(localized: "Aucune saison sortie pour cette série.", bundle: .app))
                .planFont(14)
                .foregroundStyle(Ink.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if errorMessage != nil {
                primary(String(localized: "Réessayer", bundle: .app)) { Task { await load() } }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Les trois réponses

    private var choices: some View {
        VStack(spacing: 10) {
            choice(
                String(localized: "J'ai tout vu", bundle: .app),
                seasons.count == 1
                    ? String(localized: "La saison va dans ta galerie", bundle: .app)
                    : String(localized: "Les \(seasons.count) saisons vont dans ta galerie", bundle: .app),
                isPrimary: true
            ) {
                save(seen: seasons)
            }
            choice(
                String(localized: "Je la regarde", bundle: .app),
                String(localized: "On note ta saison et ton épisode", bundle: .app)
            ) {
                selected = seasons.first?.number
                episode = 1
                show(.watching)
            }
            choice(
                String(localized: "J'ai arrêté en route", bundle: .app),
                String(localized: "On garde les saisons que tu as finies", bundle: .app)
            ) {
                selected = nil
                show(.stopped)
            }
        }
        .disabled(isSaving)
    }

    private func choice(
        _ title: String, _ detail: String, isPrimary: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .planFont(16, weight: .semibold)
                    .foregroundStyle(isPrimary ? Ink.ground : Ink.ink)
                Text(detail)
                    .planFont(13)
                    .foregroundStyle(isPrimary ? Ink.ground.opacity(0.75) : Ink.ink2)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(
                isPrimary ? Ink.paper : Ink.ink.opacity(0.09),
                in: RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
            )
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
    }

    // MARK: - Je la regarde

    private var currentSeason: TVSeasonListing? {
        seasons.first { $0.number == selected }
    }

    private var watching: some View {
        VStack(alignment: .leading, spacing: 14) {
            prompt(String(localized: "Quelle saison regardes-tu ?", bundle: .app))
            chips(isWatching: true)

            if let season = currentSeason, season.episodeCount > 1 {
                stepper(season.episodeCount)
            }

            if let season = currentSeason {
                note(watchingNote(season))
                primary(String(localized: "Enregistrer", bundle: .app)) {
                    save(seen: seasons.filter { $0.number < season.number }, watching: season)
                }
            }
        }
    }

    private func watchingNote(_ season: TVSeasonListing) -> String {
        let before = seasons.filter { $0.number < season.number }
        guard let first = before.first, let last = before.last else {
            return String(localized: "Saison \(season.number) dans ta watchlist, à l'épisode \(episode).", bundle: .app)
        }
        return before.count == 1
            ? String(localized: "Saison \(first.number) dans ta galerie. Saison \(season.number) dans ta watchlist, à l'épisode \(episode).", bundle: .app)
            : String(localized: "Saisons \(first.number) à \(last.number) dans ta galerie. Saison \(season.number) dans ta watchlist, à l'épisode \(episode).", bundle: .app)
    }

    private func stepper(_ total: Int) -> some View {
        HStack {
            stepButton("minus", String(localized: "Épisode précédent", bundle: .app), isEnabled: episode > 1) {
                episode -= 1
            }
            Spacer(minLength: 8)
            VStack(spacing: 2) {
                Text("Prochain épisode", bundle: .app)
                    .planFont(13)
                    .foregroundStyle(Ink.ink2)
                Text(String(localized: "\(episode) sur \(total)", bundle: .app))
                    .planFont(20, weight: .bold)
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            stepButton("plus", String(localized: "Épisode suivant", bundle: .app), isEnabled: episode < total) {
                episode += 1
            }
        }
        .padding(10)
        .background(Ink.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
    }

    private func stepButton(
        _ symbol: String, _ label: String, isEnabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Ink.ink)
                .frame(width: 44, height: 44)
                .background(Ink.ink.opacity(0.12), in: Circle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.92))
        // Tenu appuyé, il avance seul : certaines saisons font cent épisodes.
        .buttonRepeatBehavior(.enabled)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    // MARK: - J'ai arrêté

    private var stopped: some View {
        VStack(alignment: .leading, spacing: 14) {
            prompt(String(localized: "Quelle est la dernière saison que tu as finie ?", bundle: .app))
            chips(isWatching: false)

            Button {
                selected = 0
                Haptics.selection()
            } label: {
                Text("Je n'ai fini aucune saison", bundle: .app)
                    .planFont(14, weight: .medium)
                    .foregroundStyle(selected == 0 ? Ink.ground : Ink.ink2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(
                        selected == 0 ? Ink.paper : .clear,
                        in: RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle(scale: 0.98))
            .accessibilityAddTraits(selected == 0 ? [.isSelected] : [])

            if let selected {
                let finished = seasons.filter { $0.number <= selected }
                note(stoppedNote(finished))
                primary(String(localized: "Enregistrer", bundle: .app)) {
                    save(seen: finished)
                }
            }
        }
    }

    private func stoppedNote(_ finished: [TVSeasonListing]) -> String {
        guard let first = finished.first, let last = finished.last else {
            return String(localized: "On ne te proposera plus cette série.", bundle: .app)
        }
        return finished.count == 1
            ? String(localized: "Saison \(first.number) dans ta galerie. On ne te proposera pas la suite.", bundle: .app)
            : String(localized: "Saisons \(first.number) à \(last.number) dans ta galerie. On ne te proposera pas la suite.", bundle: .app)
    }

    // MARK: - Les pièces

    private func prompt(_ text: String) -> some View {
        Text(text)
            .planFont(14, weight: .semibold)
            .foregroundStyle(Ink.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .planFont(13)
            .monospacedDigit()
            .foregroundStyle(Ink.ink2)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    /// Les saisons sorties. Au-delà de deux rangées elles tiennent sur une
    /// seule, qui défile : une grille de trente pastilles poussait l'épisode et
    /// « Enregistrer » hors de l'écran.
    @ViewBuilder
    private func chips(isWatching: Bool) -> some View {
        if seasons.count <= 10 {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 10)], spacing: 10) {
                ForEach(seasons) { chip($0.number, isWatching: isWatching) }
            }
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(seasons) { chip($0.number, isWatching: isWatching) }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .padding(.horizontal, -20)
            .frame(height: 52)
        }
    }

    /// Pleine : la saison ira en galerie. Cerclée : celle qu'on regarde.
    private func chip(_ number: Int, isWatching: Bool) -> some View {
        let isCurrent = isWatching && number == selected
        let isFilled = (selected.map { isWatching ? number < $0 : number <= $0 }) ?? false

        return Button {
            selected = number
            episode = 1
            Haptics.selection()
        } label: {
            Text(verbatim: "\(number)")
                .planFont(17, weight: .semibold)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isFilled ? Ink.ground : Ink.ink)
                .frame(width: 52, height: 52)
                .background(
                    isFilled ? Ink.paper : (isCurrent ? .clear : Ink.ink.opacity(0.09)),
                    in: Circle()
                )
                .overlay {
                    if isCurrent { Circle().strokeBorder(Ink.paper, lineWidth: 2) }
                }
        }
        .buttonStyle(PressableScaleStyle(scale: 0.92))
        .accessibilityLabel(String(localized: "Saison \(number)", bundle: .app))
        .accessibilityAddTraits(number == selected ? [.isSelected] : [])
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(isSaving ? String(localized: "Enregistrement…", bundle: .app) : title)
                .planFont(15.5, weight: .semibold)
                .foregroundStyle(Ink.ground)
                .frame(maxWidth: .infinity, minHeight: Metrics.button)
                .background(Ink.paper, in: RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
                .opacity(isSaving ? 0.6 : 1)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.985))
        .disabled(isSaving)
    }

    // MARK: - Les données

    private func show(_ next: Page) {
        errorMessage = nil
        withAnimation(Metrics.unfold) { page = next }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            seasons = try await tvClient.series(id: card.tmdbId).seasons.filter(\.isReleased)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Tout part dans le même envoi : les saisons vues, puis la saison
    /// regardée. Sans saison à ranger, la série est écartée pour de bon.
    private func save(seen: [TVSeasonListing], watching: TVSeasonListing? = nil) {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil

        let loved = question.answer == .loved
        let disliked = question.answer == .disliked
        var decisions = seen.enumerated().map { index, season in
            PendingSwipe(
                card: card.season(season), decision: .seen, loved: loved, disliked: disliked,
                // La première est la réponse à la carte : elle seule compte dans
                // le rendement du deck.
                via: index == 0 ? .deck : .saga
            )
        }
        if let watching {
            decisions.append(PendingSwipe(
                card: card.season(watching, nextEpisode: episode), decision: .watchlist,
                via: seen.isEmpty ? .deck : .saga
            ))
        }
        if decisions.isEmpty {
            var dropped = PendingSwipe(card: card, decision: .skipped)
            dropped.stopped = true
            decisions = [dropped]
        }

        Task {
            do {
                // `recordSwipes` plafonne les décisions par appel.
                for chunk in decisions.chunked(into: 40) {
                    try await recorder.record(chunk)
                }
                Haptics.success()
                isSaving = false
                onSaved(decisions)
            } catch {
                isSaving = false
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
