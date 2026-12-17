//
//  HallCelebrationView.swift
//  Cinechill_iOS
//

import SwiftUI
import UIKit

/// Un artiste entre dans le hall of fame.
///
/// Son portrait est d'abord éteint. Les films vus montent un à un dans la
/// barre ; quand elle est pleine, la lumière gagne le portrait de bas en haut,
/// et ses deux voisins du hall paraissent de chaque côté. Deux secondes
/// environ, qu'un toucher abrège. C'est rare, et ça se regarde une fois : le
/// seul endroit du hall où le mouvement est là pour lui-même. Mouvement
/// réduit : l'image finale, d'un fondu.
///
/// Plusieurs entrées d'un coup (la première visite, une galerie importée) : un
/// seul écran pour tous.
struct HallCelebrationView: View {
    let celebration: HallCelebration
    /// Ceux qui y sont déjà, deux au plus.
    let neighbors: [HallArtist]
    let progress: ArtistProgress
    let posters: [String]
    let onShowHall: () -> Void
    let onLater: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Les affiches montrées, puis celles entrées dans la barre.
    @State private var shown = 0
    @State private var landed = 0
    @State private var portraitIsIn = false
    /// Zéro éteint, un allumé.
    @State private var lit = 0.0
    @State private var isSettled = false

    private static let rise = Animation.timingCurve(0.77, 0, 0.175, 1, duration: 0.42)
    private static let appear = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.3)
    private static let light = Animation.timingCurve(0.77, 0, 0.175, 1, duration: 0.64)

    private var single: HallEntry? { celebration.entries.count == 1 ? celebration.entries.first : nil }

    var body: some View {
        GeometryReader { proxy in
            let isTall = proxy.size.height > 700 && !dynamicTypeSize.isAccessibilitySize
            let width = min(proxy.size.width - 2 * Metrics.margin, 340)

            VStack(spacing: 0) {
                Spacer(minLength: 12)

                if let single {
                    let portraitWidth = min(proxy.size.height * (isTall ? 0.46 : 0.32) * 2 / 3, width * 0.74)
                    trio(single.artist, width: portraitWidth)
                    bar(width: width)
                        .padding(.top, 26)
                        .opacity(portraitIsIn ? 1 : 0)
                        .zIndex(1)
                } else {
                    group(width: width, isTall: isTall)
                }

                Spacer(minLength: 20)

                words
                    .opacity(isSettled ? 1 : 0)
                    .offset(y: isSettled || reduceMotion ? 0 : 10)
                    .allowsHitTesting(isSettled)
            }
            .frame(maxWidth: 420)
            .padding(.horizontal, Metrics.margin)
            .padding(.bottom, 12)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background {
            PlanGround()
                .ignoresSafeArea()
                .onTapGesture { settle() }
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onLater)
        .task { await play() }
    }

    // MARK: - Les portraits

    private func trio(_ artist: HallArtist, width: CGFloat) -> some View {
        HallPortrait(artist, isLarge: true)
            .overlay {
                HallPortrait(artist, isLarge: true)
                    .grayscale(1)
                    .overlay(Ink.ground.opacity(0.66))
                    .mask(alignment: .top) {
                        Rectangle().scaleEffect(y: 1 - lit, anchor: .top)
                    }
            }
            .frame(width: width)
            .scaleEffect(portraitIsIn || reduceMotion ? 1 : 0.94)
            .opacity(portraitIsIn ? 1 : 0)
            .background {
                ForEach(Array(neighbors.enumerated()), id: \.element.id) { index, neighbor in
                    let side: CGFloat = index == 0 ? -1 : 1
                    HallPortrait(neighbor)
                        .overlay(Ink.ground.opacity(0.5))
                        .frame(width: width * 0.85)
                        .offset(x: side * (width * 0.925 + 16 + (isSettled || reduceMotion ? 0 : 18)))
                        .opacity(isSettled ? 1 : 0)
                }
            }
    }

    /// Six portraits au plus : le titre dit le nombre.
    private func group(width: CGFloat, isTall: Bool) -> some View {
        let people = celebration.entries.prefix(isTall ? 6 : 3).map(\.artist)
        let size = (width - 2 * 12) / 3
        let columns = Array(repeating: GridItem(.fixed(size), spacing: 12, alignment: .top), count: min(3, people.count))
        return LazyVGrid(columns: columns, spacing: 16) {
            ForEach(Array(people.enumerated()), id: \.element.id) { index, artist in
                VStack(alignment: .leading, spacing: 8) {
                    HallPortrait(artist)
                    Text(verbatim: artist.name)
                        .planFont(13, weight: .medium)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                .scaleEffect(portraitIsIn || reduceMotion ? 1 : 0.94)
                .opacity(portraitIsIn ? 1 : 0)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : Self.appear.delay(Double(index) * 0.07), value: portraitIsIn)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - La barre et les affiches

    private func bar(width: CGFloat) -> some View {
        let filled = posters.isEmpty || isSettled ? 1 : Double(landed) / Double(posters.count)
        return HallBar(fraction: portraitIsIn ? filled : 0)
            .frame(width: width)
            .overlay {
                ZStack {
                    ForEach(Array(posters.enumerated()), id: \.offset) { index, path in
                        let isIn = index < landed
                        // Chaque affiche vise la part de barre qu'elle remplit.
                        let target = width * (Double(index) + 0.5) / Double(posters.count) - width / 2
                        PosterTile(posterPath: path, title: "", width: 58)
                            .scaleEffect(isIn ? 0.12 : 1)
                            .offset(x: isIn ? target : 0, y: isIn ? 0 : 118)
                            .opacity(index < shown && !isIn && !isSettled ? 1 : 0)
                    }
                }
            }
            .accessibilityHidden(true)
    }

    // MARK: - Les mots

    private var words: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Text(verbatim: title)
                    .planTitle(27)
                    .foregroundStyle(Ink.paper)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: summary)
                    .planFont(15)
                    .monospacedDigit()
                    .foregroundStyle(Ink.ink2)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)

            PlanButton(title: String(localized: "Voir mon hall of fame", bundle: .app), action: onShowHall)
                .padding(.top, 24)
            Button(action: onLater) {
                Text("Plus tard", bundle: .app)
                    .planFont(14)
                    .foregroundStyle(Ink.ink2)
                    .frame(maxWidth: .infinity, minHeight: Metrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle())
            .padding(.top, 6)
        }
    }

    private var title: String {
        single.map { String(localized: "\($0.artist.name) entre dans ton hall of fame", bundle: .app) }
            ?? String(localized: "\(celebration.entries.count) artistes entrent dans ton hall of fame", bundle: .app)
    }

    private var summary: String {
        guard single != nil else {
            return String(localized: "Tu as vu au moins la moitié de leurs films.", bundle: .app)
        }
        return switch (progress.isComplete, progress.hasSeries) {
        case (true, false): String(localized: "Tu as vu ses \(progress.total) films.", bundle: .app)
        case (true, true): String(localized: "Tu as vu ses \(progress.total) titres.", bundle: .app)
        case (false, false): String(localized: "Tu as vu \(progress.seen) de ses \(progress.total) films.", bundle: .app)
        case (false, true): String(localized: "Tu as vu \(progress.seen) de ses \(progress.total) titres.", bundle: .app)
        }
    }

    // MARK: - Le déroulé

    private func play() async {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Self.appear) { portraitIsIn = true }
        guard !reduceMotion else { return settle() }
        guard single != nil else {
            try? await Task.sleep(for: .milliseconds(620))
            return settle()
        }
        try? await Task.sleep(for: .milliseconds(320))

        // Une affiche part pendant que les deux suivantes se montrent.
        for step in 0 ..< posters.count + 2 {
            guard !isSettled, !Task.isCancelled else { return }
            withAnimation(Self.appear) { shown = min(posters.count, step + 1) }
            withAnimation(Self.rise) { landed = max(0, step - 1) }
            try? await Task.sleep(for: .milliseconds(140))
        }
        guard !isSettled, !Task.isCancelled else { return }
        try? await Task.sleep(for: .milliseconds(260))
        settle()
    }

    /// La lumière, puis les voisins et les mots. Un toucher y mène tout de
    /// suite.
    private func settle() {
        guard !isSettled, !Task.isCancelled else { return }
        Haptics.success()
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Self.light) { lit = 1 }
        withAnimation(.easeOut(duration: 0.3).delay(reduceMotion || single == nil ? 0 : 0.35)) { isSettled = true }
    }
}

extension HallCelebrationView {
    /// Douze affiches au plus, prises d'un bout à l'autre de la filmographie :
    /// quatre-vingts films ne font pas durer l'écran quatre-vingts pas.
    init(
        celebration: HallCelebration, neighbors: [HallArtist], library: [GalleryEntry],
        onShowHall: @escaping () -> Void, onLater: @escaping () -> Void
    ) {
        let titles = celebration.entries.first?.titles ?? []
        let paths = Dictionary(library.map { ($0.id, $0.posterPath) }, uniquingKeysWith: { first, _ in first })
        let all = titles.reversed().compactMap { title -> String? in
            title.entryIDs.first.flatMap { paths[$0] ?? nil }
        }
        let step = max(1, Double(all.count) / 12)
        self.init(
            celebration: celebration,
            neighbors: neighbors,
            progress: ArtistProgress(titles, in: Set(library.map(\.id))),
            posters: (0 ..< min(12, all.count)).map { all[Int(Double($0) * step)] },
            onShowHall: onShowHall,
            onLater: onLater
        )
    }
}

/// Pose une vue par-dessus tout ce qui est à l'écran.
///
/// Le « Vu » qui fait entrer un artiste se touche souvent sur la page de l'artiste, ouverte en
/// plein écran au-dessus des onglets. Une planche posée dans `MainTabView`
/// resterait cachée dessous, et SwiftUI ne présente rien depuis une vue qui
/// présente déjà : on part donc du contrôleur visible.
enum TopPresenter {
    /// Faux si rien n'a pu s'afficher.
    static func present(_ view: some View) async -> Bool {
        for _ in 0 ..< 12 {
            guard !Task.isCancelled else { return false }
            if let top, !top.isBeingPresented, !top.isBeingDismissed, !(top is UIAlertController) {
                let host = UIHostingController(rootView: view.dynamicTypeSize(...DynamicTypeSize.accessibility2))
                host.modalPresentationStyle = .overFullScreen
                host.modalTransitionStyle = .crossDissolve
                host.overrideUserInterfaceStyle = .dark
                host.view.backgroundColor = .clear
                top.present(host, animated: true)
                return true
            }
            // Une feuille est en mouvement : on la laisse finir.
            try? await Task.sleep(for: .milliseconds(300))
        }
        return false
    }

    static func dismissTop() async {
        guard let top, top.presentingViewController != nil else { return }
        await withCheckedContinuation { done in
            top.dismiss(animated: true) { done.resume() }
        }
    }

    private static var top: UIViewController? {
        var controller = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.rootViewController
        while let next = controller?.presentedViewController { controller = next }
        return controller
    }
}
