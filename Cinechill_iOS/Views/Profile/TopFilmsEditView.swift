//
//  TopFilmsEditView.swift
//  Cinechill_iOS
//

import SwiftUI

/// Ranger son top 10 : déplacer un film, le retirer, en ajouter.
///
/// Une vraie `List` : elle apporte la poignée, le défilement au bord pendant
/// le geste et le déplacement au lecteur d'écran.
struct TopFilmsEditView: View {
    @EnvironmentObject private var libraryStore: LibraryStore
    @State private var opensPicker = false
    private var top: TopFilmsStore { .shared }

    var body: some View {
        let films = top.films(in: libraryStore.galleryFilms)
        List {
            Text("Tout le monde le voit sur ton profil. Déplace un film pour changer son rang.", bundle: .app)
                .planFont(14)
                .foregroundStyle(Ink.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .topFilmsRow()
                .moveDisabled(true)

            ForEach(Array(films.enumerated()), id: \.element.id) { index, film in
                HStack(spacing: 12) {
                    TopFilmRank(index + 1)
                    PosterTile(posterPath: film.posterPath, title: film.title, width: 44)
                        .accessibilityHidden(true)
                    TopFilmTitle(film: film)
                    Button { remove(film, from: films) } label: {
                        Image(systemName: "xmark")
                            .planFont(13, weight: .medium)
                            .foregroundStyle(Ink.ink2)
                            .frame(width: 36, height: Metrics.control)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(String(localized: "Retirer \(film.title)", bundle: .app))
                }
                .topFilmsRow()
            }
            .onMove { source, target in
                var ids = films.map(\.id)
                ids.move(fromOffsets: source, toOffset: target)
                top.arrange(ids)
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) {
            PlanHeader(String(localized: "Mon top 10", bundle: .app)) {
                if top.isSaving {
                    CinechillSpinner(size: 16)
                        .frame(width: Metrics.control, height: Metrics.control)
                        .accessibilityLabel(String(localized: "Enregistrement…", bundle: .app))
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            TopFilmsFooter(
                notice: top.failure.map { ($0, nil) },
                onNoticeEnd: { top.acknowledgeFailure() }
            ) {
                PlanButton(title: addTitle(films.count), height: Metrics.control) { opensPicker = true }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $opensPicker) { TopFilmsPickerView() }
    }

    private func remove(_ film: MediaItem, from films: [MediaItem]) {
        withAnimation(Metrics.unfold) { top.arrange(films.map(\.id).filter { $0 != film.id }) }
    }

    private func addTitle(_ count: Int) -> String {
        switch count {
        case 0: String(localized: "Choisir mes films", bundle: .app)
        case TopFilmsStore.limit: String(localized: "Changer mes films", bundle: .app)
        default: String(localized: "Ajouter un film · \(count) sur 10", bundle: .app)
        }
    }
}

/// Choisir ses films préférés : on les touche dans l'ordre, la case prend leur
/// rang. Rien ne part avant « Enregistrer ».
struct TopFilmsPickerView: View {
    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var picked: [String]?
    @State private var filter = ""
    @State private var isSaving = false
    @State private var notice: (title: String, detail: String?)?
    private var top: TopFilmsStore { .shared }

    /// Les coups de cœur d'abord : c'est là que sont les films préférés.
    private var films: [GalleryEntry] {
        libraryStore.galleryFilms
            .filter { !$0.isDisliked }
            .sorted {
                if $0.isLoved != $1.isLoved { return $0.isLoved }
                return $0.addedAt > $1.addedAt
            }
    }

    var body: some View {
        let all = films
        let current = picked ?? top.films(in: all).map(\.id)
        let needle = SocialStore.normalize(filter)
        let shown = needle.isEmpty ? all : all.filter { SocialStore.normalize($0.title).contains(needle) }

        Group {
            if all.isEmpty {
                HallEmptyState(
                    icon: .salle,
                    title: String(localized: "Ta galerie est vide", bundle: .app),
                    message: String(localized: "Ajoute les films que tu as vus pour choisir tes préférés.", bundle: .app)
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Text("Touche tes films préférés dans l'ordre. Tu pourras changer leur rang ensuite.", bundle: .app)
                            .planFont(14)
                            .foregroundStyle(Ink.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, Metrics.margin)
                            .padding(.top, 14)
                            .padding(.bottom, 12)
                        if all.count > 8 {
                            HallSearchField(
                                placeholder: String(localized: "Chercher dans ta galerie", bundle: .app), text: $filter
                            )
                            .padding(.horizontal, 18)
                            .padding(.bottom, 10)
                        }
                        if shown.isEmpty {
                            Text("Aucun film de ta galerie ne correspond.", bundle: .app)
                                .planFont(13)
                                .foregroundStyle(Ink.ink2)
                                .padding(.horizontal, Metrics.margin)
                                .padding(.top, 12)
                        }
                        ForEach(shown) { row($0, current: current) }
                    }
                    .padding(.bottom, 12)
                    .wideColumn()
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .frame(maxWidth: .infinity)
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) { PlanHeader(String(localized: "Mon top 10", bundle: .app)) { EmptyView() } }
        .safeAreaInset(edge: .bottom) {
            if !all.isEmpty {
                TopFilmsFooter(notice: notice, onNoticeEnd: { notice = nil }) {
                    PlanButton(
                        title: saveTitle(current.count),
                        loadingTitle: String(localized: "Enregistrement…", bundle: .app),
                        isLoading: isSaving,
                        isEnabled: !current.isEmpty || !top.ids.isEmpty,
                        height: Metrics.control
                    ) {
                        Task { await save(current) }
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await top.loadIfNeeded() }
    }

    private func row(_ entry: GalleryEntry, current: [String]) -> some View {
        let rank = current.firstIndex(of: entry.id).map { $0 + 1 }
        return Button {
            toggle(entry.id, in: current)
        } label: {
            HStack(spacing: 12) {
                PosterTile(posterPath: entry.posterPath, title: entry.title, width: 44)
                TopFilmTitle(film: entry.mediaItem, isLoved: entry.isLoved)
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(rank == nil ? Ink.ruleSet : .clear, lineWidth: 1)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .fill(rank == nil ? .clear : Ink.light)
                    )
                    .overlay {
                        if let rank {
                            Text(verbatim: "\(rank)")
                                .font(.system(size: 13, weight: .semibold)) // tient dans la case
                                .monospacedDigit()
                                .foregroundStyle(Ink.ground)
                        }
                    }
                    .frame(width: 24, height: 24)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .disabled(isSaving)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [
            entry.title,
            entry.isLoved ? String(localized: "Coup de cœur", bundle: .app) : nil,
        ].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityValue(rank.map { String(localized: "Numéro \($0)", bundle: .app) } ?? "")
        .accessibilityAddTraits(rank == nil ? .isButton : [.isButton, .isSelected])
    }

    private func toggle(_ id: String, in current: [String]) {
        if current.contains(id) {
            picked = current.filter { $0 != id }
        } else if current.count < TopFilmsStore.limit {
            Haptics.impact(.light)
            picked = current + [id]
        } else {
            notice = (
                String(localized: "Ton top 10 est complet", bundle: .app),
                String(localized: "Retire un film pour en ajouter un autre.", bundle: .app)
            )
        }
    }

    private func save(_ ids: [String]) async {
        guard !isSaving else { return }
        isSaving = true
        let failure = await top.save(ids)
        isSaving = false
        if let failure {
            Haptics.warning()
            notice = (failure, nil)
        } else {
            Haptics.success()
            dismiss()
        }
    }

    private func saveTitle(_ count: Int) -> String {
        if count > 0 { return String(localized: "Enregistrer · \(count) sur 10", bundle: .app) }
        return top.ids.isEmpty
            ? String(localized: "Choisis au moins un film", bundle: .app)
            : String(localized: "Vider mon top 10", bundle: .app)
    }
}

/// Le bas d'un écran de liste : le bouton, et un mot juste au-dessus quand il y
/// a quelque chose à dire.
struct TopFilmsFooter<Action: View>: View {
    let notice: (title: String, detail: String?)?
    let onNoticeEnd: () -> Void
    @ViewBuilder let action: Action

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            PlanEdge()
            action
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .wideColumn(Wide.actions + 2 * Metrics.margin)
        }
        .background(Ink.ground)
        .overlay(alignment: .top) {
            Group {
                if let notice { HallNoticePlate(title: notice.title, detail: notice.detail) }
            }
            .padding(.horizontal, Metrics.margin)
            .alignmentGuide(.top) { $0[.bottom] + 12 }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14)))
            .allowsHitTesting(false)
        }
        .animation(.easeOut(duration: 0.22), value: notice?.title)
        .task(id: notice?.title) {
            guard let notice else { return }
            AccessibilityNotification.Announcement([notice.title, notice.detail].compactMap { $0 }.joined(separator: ". ")).post()
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            onNoticeEnd()
        }
    }
}

private extension View {
    func topFilmsRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparatorTint(Ink.rule)
            .listRowInsets(EdgeInsets(top: 10, leading: Metrics.margin, bottom: 10, trailing: 12))
    }
}
