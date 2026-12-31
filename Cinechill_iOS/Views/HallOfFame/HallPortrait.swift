//
//  HallPortrait.swift
//  Cinechill_iOS
//

import SwiftUI

/// Le portrait d'un artiste, au format d'une affiche.
///
/// Il remplit la largeur qu'on lui donne. Aucune jauge ni contour dessus : être
/// dans le hall suffit.
struct HallPortrait: View {
    let name: String
    let profilePath: String?
    /// La grande image, pour un portrait qui prend la moitié de l'écran.
    var isLarge = false
    /// La petite, pour un visage de quelques dizaines de points posé contre un
    /// nom : `w342` y pesait cinq fois ce qu'il fallait.
    var isSmall = false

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
                shape.strokeBorder(Ink.rule, lineWidth: 1)
            }
            .accessibilityHidden(true)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
    }

    private var url: URL? {
        guard let profilePath, !profilePath.isEmpty else { return nil }
        let size = isLarge ? "h632" : isSmall ? "w185" : "w342"
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(profilePath)")
    }
}

extension HallPortrait {
    init(_ artist: HallArtist, isLarge: Bool = false, isSmall: Bool = false) {
        self.init(name: artist.name, profilePath: artist.profilePath, isLarge: isLarge, isSmall: isSmall)
    }
}

/// Où l'on en est : avant l'entrée la barre va jusqu'au seuil, après jusqu'au
/// dernier film.
struct HallBar: View {
    let fraction: Double
    var height: CGFloat = 8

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
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .animation(reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.5), value: fraction)
        .accessibilityHidden(true)
    }
}

/// Une personne en ligne : le portrait, le nom, et où elle en est de son entrée
/// dans le hall. Rien à toucher d'autre que la ligne : on n'ajoute personne à la
/// main.
struct ArtistRow: View {
    let artist: HallArtist
    /// Ses titres qui comptent, si on les a.
    let titles: [CountedTitle]?
    /// Ce qu'on en dit sans eux.
    var fallback = ""
    /// Quand on l'ouvre, pour les récents de la recherche.
    var onOpen: () -> Void = {}

    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var hall: HallOfFameStore { .shared }

    var body: some View {
        let progress = titles.map { ArtistProgress($0, in: libraryStore.galleryIDs) }
        let isIn = hall.contains(artist.id)
        // Déjà entré, masqué, ou trop peu de films : plus d'entrée à attendre.
        let isOnTheWay = progress.map {
            !isIn && !hall.hidden.contains(artist.id) && $0.canEnter && !$0.hasEarnedEntry
        } ?? false
        // Aux tailles d'accessibilité l'étiquette passe dessous : à côté, elle
        // coupait le nom à quelques lettres.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))

        NavigationLink { ArtistPageView(person: CastPerson(artist)) } label: {
            layout {
                HStack(spacing: 12) {
                    HallPortrait(artist, isSmall: true).frame(width: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: artist.name)
                            .planFont(14.5, weight: .medium)
                            .foregroundStyle(Ink.ink)
                            .lineLimit(2)
                        Text(verbatim: detail(progress, isIn: isIn))
                            .planFont(12.5)
                            .monospacedDigit()
                            .foregroundStyle(Ink.ink2)
                            .lineLimit(2)
                        if isOnTheWay, let progress {
                            HallBar(fraction: progress.entryFraction, height: 4).padding(.top, 5)
                        } else if hall.isCounting(artist.id) {
                            // La place de la barre, le temps de compter.
                            HallBar(fraction: 0, height: 4).padding(.top, 5)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if isIn {
                    HallTag(String(localized: "Dans ton hall", bundle: .app))
                } else if isOnTheWay, let progress {
                    Text(progress.remainingText)
                        .planFont(13, weight: progress.seen == 0 ? .regular : .semibold)
                        .monospacedDigit()
                        .foregroundStyle(progress.seen == 0 ? Ink.ink2 : Ink.paper)
                        .fixedSize()
                }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .simultaneousGesture(TapGesture().onEnded(onOpen))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func detail(_ progress: ArtistProgress?, isIn: Bool) -> String {
        guard let progress else { return fallback.isEmpty ? artist.job : "\(artist.job) · \(fallback)" }
        return "\(artist.job) · \(isIn ? progress.shortText : progress.seenText)"
    }
}

/// Un état acquis, en toutes lettres : « Dans ton hall », « Déjà vu ». Ce n'est
/// pas un bouton, donc ni filet ni aplat clair.
struct HallTag: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .planFont(12.5)
            .foregroundStyle(Ink.ink)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Ink.ink.opacity(0.12), in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .fixedSize()
    }
}

// MARK: - Les mots du hall

/// Le mot qui dit qu'un retrait ou un retour a échoué. Le magasin est partagé,
/// le mot aussi.
private struct HallNoticeModifier: ViewModifier {
    @State private var hall = HallOfFameStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                Group {
                    if let failure = hall.failure { HallNoticePlate(title: failure) }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.bottom, 16)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14)))
                .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.22), value: hall.failure)
            .task(id: hall.failure) {
                guard let failure = hall.failure else { return }
                AccessibilityNotification.Announcement(failure).post()
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                hall.acknowledgeFailure()
            }
    }
}

/// La plaque d'un mot posé en bas de l'écran.
struct HallNoticePlate: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title)
                .planFont(13.5, weight: .medium)
                .foregroundStyle(Ink.ink)
            if let detail {
                Text(verbatim: detail)
                    .planFont(12.5)
                    .foregroundStyle(Ink.ink2)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                Text("Son portrait disparaît de ton profil et on ne te préviendra plus de ses sorties. Tu pourras le remettre quand tu veux.", bundle: .app)
                    .planFont(13.5)
                    .foregroundStyle(Ink.ink2)
                    .padding(.top, 8)
                PlanButton(
                    title: String(localized: "Retirer de mon hall of fame", bundle: .app),
                    isLoading: isBusy
                ) {
                    hall.hide(artist.id)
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
