//
//  RemovalQuestions.swift
//  Cinechill_iOS
//

import SwiftUI

extension View {
    /// Demande avant de sortir un titre de la galerie. La même question partout :
    /// la fiche d'une saison et l'appui long le faisaient sans rien demander.
    func asksBeforeLeavingGallery(_ item: Binding<MediaItem?>) -> some View {
        modifier(GalleryLeavingQuestion(item: item))
    }

    /// Demande, pour une saison commencée, si la série s'arrête là.
    func asksBeforeLeavingSeries(_ entry: Binding<WatchlistEntry?>) -> some View {
        modifier(SeriesLeavingQuestion(entry: entry))
    }

    /// Le mot qui suit un retrait de la watchlist, avec « Remettre », et celui
    /// d'une écriture qui n'est pas passée. À poser sur les onglets et sur
    /// chaque écran qui les recouvre : dessous, personne ne les verrait.
    ///
    /// - Parameter announces: un seul des écrans superposés parle à VoiceOver.
    func libraryToasts(announces: Bool = false) -> some View {
        modifier(WriteFailureToastHost(announces: announces))
            .modifier(RemovalToastHost(announces: announces))
    }
}

private struct GalleryLeavingQuestion: ViewModifier {
    @Binding var item: MediaItem?
    @EnvironmentObject private var libraryStore: LibraryStore

    func body(content: Content) -> some View {
        content.alert(
            String(localized: "Retirer de ta galerie", bundle: .app),
            isPresented: Binding(get: { item != nil }, set: { if !$0 { item = nil } }),
            presenting: item
        ) { item in
            Button(String(localized: "Retirer", bundle: .app), role: .destructive) {
                libraryStore.removeFromGallery(item)
            }
            Button(String(localized: "Annuler", bundle: .app), role: .cancel) {}
        } message: { item in
            Text(consequence(of: item))
        }
    }

    private func consequence(of item: MediaItem) -> String {
        switch (item.season != nil, libraryStore.isLoved(item)) {
        case (false, true): String(localized: "Le film quitte ta galerie, et ton coup de cœur avec lui.", bundle: .app)
        case (false, false): String(localized: "Le film ne comptera plus comme vu.", bundle: .app)
        case (true, true): String(localized: "La saison quitte ta galerie, et ton coup de cœur avec elle.", bundle: .app)
        case (true, false): String(localized: "La saison ne comptera plus comme vue.", bundle: .app)
        }
    }
}

private struct SeriesLeavingQuestion: ViewModifier {
    @Binding var entry: WatchlistEntry?
    @EnvironmentObject private var libraryStore: LibraryStore

    func body(content: Content) -> some View {
        content.alert(
            String(localized: "Tu arrêtes cette série ?", bundle: .app),
            isPresented: Binding(get: { entry != nil }, set: { if !$0 { entry = nil } }),
            presenting: entry
        ) { entry in
            Button(String(localized: "Oui, je l'arrête", bundle: .app), role: .destructive) {
                libraryStore.removeFromWatchlist(entry.mediaItem)
            }
            Button(String(localized: "Non, la retirer seulement", bundle: .app)) {
                libraryStore.removeFromWatchlist(entry.mediaItem, dropsSeries: false)
            }
            Button(String(localized: "Annuler", bundle: .app), role: .cancel) {}
        } message: { _ in
            Text("Si tu l'arrêtes, on ne te la proposera plus.", bundle: .app)
        }
    }
}

/// Une écriture de la bibliothèque qui n'a pas abouti. Le bouton touché est
/// déjà revenu à son état d'avant : ce mot dit pourquoi, quel que soit l'écran
/// d'où elle est partie.
private struct WriteFailureToastHost: ViewModifier {
    let announces: Bool
    @EnvironmentObject private var libraryStore: LibraryStore

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let failure = libraryStore.writeFailure {
                let title = failure.count > 1
                    ? String(localized: "\(failure.count) titres pas enregistrés", bundle: .app)
                    : String(localized: "Pas enregistré", bundle: .app)
                let advice = String(localized: "Vérifie ta connexion et réessaie.", bundle: .app)
                PlanToast(title: title, destination: advice, showsMark: false) {
                    libraryStore.acknowledgeWriteFailure(failure.id)
                }
                .id(failure.id)
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 10)
                .task(id: failure.id) {
                    // Le toast se tait pour ne pas doubler l'annonce du deck ; un
                    // échec, lui, n'est annoncé par personne d'autre.
                    if announces { AccessibilityNotification.Announcement("\(title). \(advice)").post() }
                }
            }
        }
    }
}

private struct RemovalToastHost: ViewModifier {
    let announces: Bool
    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            ZStack(alignment: .top) {
                if let removal = libraryStore.lastRemoval {
                    RemovalToast(removal: removal) { libraryStore.undoRemoval(removal) }
                        .id(removal.id)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                        .task(id: removal.id) { await expire(removal) }
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 10)
            .animation(.easeOut(duration: 0.22), value: libraryStore.lastRemoval?.id)
        }
    }

    /// Cinq secondes, le temps de lire et de toucher. Avec VoiceOver, il faut
    /// aussi le temps de trouver le bouton.
    private func expire(_ removal: WatchlistRemoval) async {
        if announces {
            AccessibilityNotification.Announcement(
                String(localized: "Retiré de ta watchlist. Un bouton en haut de l'écran le remet.", bundle: .app)
            ).post()
        }
        try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 15 : 5))
        guard !Task.isCancelled else { return }
        libraryStore.acknowledgeRemoval(removal.id)
    }
}

/// La plaque de `PlanToast`, qui se touche.
private struct RemovalToast: View {
    let removal: WatchlistRemoval
    let onUndo: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var title: String {
        if removal.entries.count == 1, let entry = removal.entries.first { return entry.title }
        return String(localized: "\(removal.entries.count) titres", bundle: .app)
    }

    private var destination: String {
        removal.entries.count == 1
            ? String(localized: "Retiré de ta watchlist", bundle: .app)
            : String(localized: "Retirés de ta watchlist", bundle: .app)
    }

    var body: some View {
        // Aux tailles d'accessibilité, « Remettre » passe sous le titre.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))

        layout {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .planFont(14, weight: .medium)
                    .foregroundStyle(Ink.ink)
                    .lineLimit(1)
                Text(destination)
                    .planLabel()
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button {
                Haptics.impact(.light)
                onUndo()
            } label: {
                Text("Remettre", bundle: .app)
                    .planFont(14, weight: .medium)
                    .foregroundStyle(Ink.ink)
                    .fixedSize()
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle(scale: 0.96))
            .accessibilityHint(String(localized: "Remet dans ta watchlist", bundle: .app))
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: 360)
        .background(Ink.ground)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Ink.ruleSet, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }
}
