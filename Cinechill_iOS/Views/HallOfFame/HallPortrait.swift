//
//  HallPortrait.swift
//  Cinechill_iOS
//

import SwiftUI

/// Le portrait d'un artiste, au format d'une affiche, et son cadre en or quand
/// tous ses films ont été vus.
///
/// Il remplit la largeur qu'on lui donne. Aucune jauge dessus : la seule mesure
/// est la barre de la page de l'artiste.
struct HallPortrait: View {
    /// L'or du cadre. Réservé au hall of fame.
    static let gold = Color(hex: 0xE6BE5E)

    let name: String
    let profilePath: String?
    var hasGoldFrame = false
    /// La grande image, pour un portrait qui prend la moitié de l'écran.
    var isLarge = false

    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                ZStack {
                    // Sans photo, l'initiale : elle distingue deux personnes là
                    // où une silhouette grise les confondrait.
                    Ink.ground3
                    GeometryReader { proxy in
                        Text(verbatim: String(name.prefix(1)))
                            .font(.system(size: proxy.size.width * 0.42, weight: .light)) // suit le portrait
                            .foregroundStyle(Ink.ink3)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                    if let url { PosterImageView(url: url, showsPlaceholder: false) }
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(hasGoldFrame ? Self.gold : Ink.rule, lineWidth: hasGoldFrame ? 3 : 1)
            }
            .accessibilityHidden(true)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
    }

    private var url: URL? {
        guard let profilePath, !profilePath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(isLarge ? "h632" : "w342")\(profilePath)")
    }
}

extension HallPortrait {
    init(_ artist: HallArtist, hasGoldFrame: Bool = false, isLarge: Bool = false) {
        self.init(name: artist.name, profilePath: artist.profilePath, hasGoldFrame: hasGoldFrame, isLarge: isLarge)
    }
}

/// La part des films vus : une barre pleine, la seule jauge du hall.
struct HallBar: View {
    let fraction: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(Ink.rule)
                Rectangle()
                    .fill(Ink.paper)
                    .frame(width: proxy.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: 8)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .animation(reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.5), value: fraction)
        .accessibilityHidden(true)
    }
}

/// Une personne en ligne : le portrait, le nom, ce qu'on en sait, et la puce
/// qui la fait entrer dans le hall.
struct ArtistRow<Destination: View>: View {
    let artist: HallArtist
    let detail: String
    @ViewBuilder let destination: () -> Destination

    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var hall: HallOfFameStore { .shared }

    var body: some View {
        let isIn = hall.contains(artist.id)
        // Aux tailles d'accessibilité la puce passe dessous : à côté, elle
        // coupait le nom à quelques lettres.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))

        layout {
            NavigationLink(destination: destination) {
                HStack(spacing: 12) {
                    HallPortrait(artist, hasGoldFrame: hall.entry(artist.id)?.hasGoldFrame ?? false)
                        .frame(width: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: artist.name)
                            .planFont(14, weight: .medium)
                            .foregroundStyle(Ink.ink)
                            .lineLimit(2)
                        Text(verbatim: detail)
                            .planFont(12)
                            .monospacedDigit()
                            .foregroundStyle(Ink.ink2)
                            .lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle(scale: 0.98))

            WaitingChip(
                title: isIn
                    ? String(localized: "Dans le hall", bundle: .app)
                    : String(localized: "Ajouter", bundle: .app),
                isOn: isIn,
                isWaiting: hall.inFlight.contains(artist.id)
            ) {
                hall.add(artist, library: libraryStore)
            }
            .accessibilityLabel(Text(verbatim: isIn
                ? String(localized: "\(artist.name), dans ton hall of fame", bundle: .app)
                : String(localized: "Ajouter \(artist.name) à ton hall of fame", bundle: .app)))
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Les mots du hall

/// Le mot qui accueille un artiste, ou qui dit qu'une écriture a échoué. Posé
/// par chaque écran d'où l'on ajoute : le magasin est partagé, le mot aussi.
private struct HallNoticeModifier: ViewModifier {
    @State private var hall = HallOfFameStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                Group {
                    if let failure = hall.failure {
                        plate { text(failure, nil) }
                    } else if let artist = hall.lastAdded {
                        plate {
                            HallPortrait(artist).frame(width: 28)
                            text(
                                String(localized: "\(artist.name) entre dans ton hall of fame", bundle: .app),
                                // Notifications refusées : on ne promet rien.
                                NotificationPermission.shared.status == .denied
                                    ? nil
                                    : String(localized: "On te prévient quand son prochain film sort.", bundle: .app)
                            )
                        }
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.bottom, 16)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14)))
                .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.22), value: hall.lastAdded)
            .animation(.easeOut(duration: 0.22), value: hall.failure)
            .task(id: hall.lastAdded) {
                guard let artist = hall.lastAdded else { return }
                AccessibilityNotification.Announcement(
                    String(localized: "\(artist.name) entre dans ton hall of fame", bundle: .app)
                ).post()
                try? await Task.sleep(for: .seconds(2.8))
                guard !Task.isCancelled else { return }
                hall.acknowledgeAdded(artist.id)
            }
            .task(id: hall.failure) {
                guard let failure = hall.failure else { return }
                AccessibilityNotification.Announcement(failure).post()
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                hall.acknowledgeFailure()
            }
    }

    private func text(_ title: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .planFont(13.5, weight: .medium)
                .foregroundStyle(Ink.ink)
            if let detail {
                Text(detail)
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func plate<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12) { content() }
            .padding(14)
            .frame(maxWidth: 380)
            .background(Ink.ground2, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(Ink.ruleSet, lineWidth: 1)
            )
            .accessibilityElement(children: .combine)
    }
}

extension View {
    func hallNotices() -> some View { modifier(HallNoticeModifier()) }
}

// MARK: - Retirer

/// La confirmation du retrait, et ce qu'il change.
struct HallRemovalSheet: View {
    let artist: HallArtist

    @Environment(\.dismiss) private var dismiss
    @State private var contentHeight: CGFloat = 260
    @State private var bottomInset: CGFloat = 0
    private var hall: HallOfFameStore { .shared }

    var body: some View {
        let isBusy = hall.inFlight.contains(artist.id)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Retirer \(artist.name) ?", bundle: .app)
                    .planTitle(22)
                    .foregroundStyle(Ink.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("On ne te préviendra plus de ses sorties. Tes films vus ne bougent pas.", bundle: .app)
                    .planFont(13.5)
                    .foregroundStyle(Ink.ink2)
                    .padding(.top, 8)
                PlanButton(
                    title: String(localized: "Retirer de mon hall of fame", bundle: .app),
                    isLoading: isBusy
                ) {
                    hall.remove(artist.id)
                }
                .padding(.top, 22)
                Button { dismiss() } label: {
                    Text("Annuler", bundle: .app)
                        .planFont(14)
                        .foregroundStyle(Ink.ink2)
                        .frame(maxWidth: .infinity, minHeight: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle())
                .padding(.top, 6)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 28)
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        .background(Ink.ground2.ignoresSafeArea())
        .presentationDetents([.height(contentHeight + bottomInset)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Ink.ground2)
        .interactiveDismissDisabled(isBusy)
        // Réussi ou refusé, la feuille a fini : un refus se dit sur la page.
        .onChange(of: isBusy) { wasBusy, busy in
            if wasBusy, !busy { dismiss() }
        }
    }
}
