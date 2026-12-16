//
//  HallCelebrationView.swift
//  Cinechill_iOS
//

import SwiftUI
import UIKit

/// Tous les films d'un artiste sont vus.
///
/// Les affiches montent une à une dans la barre, qui se remplit ; puis l'or
/// fait le tour du portrait. Deux secondes environ, qu'un toucher abrège. C'est
/// rare, et ça se regarde une fois : le seul endroit du hall où le mouvement
/// est là pour lui-même. Mouvement réduit : l'image finale, d'un fondu.
struct HallCelebrationView: View {
    let artist: HallArtist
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
    @State private var frameTrim = 0.0
    @State private var isSettled = false

    private static let rise = Animation.timingCurve(0.77, 0, 0.175, 1, duration: 0.42)
    private static let appear = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.3)

    var body: some View {
        GeometryReader { proxy in
            let isTall = proxy.size.height > 700 && !dynamicTypeSize.isAccessibilitySize
            let width = min(proxy.size.width - 2 * Metrics.margin, 340)
            let portraitWidth = min(proxy.size.height * (isTall ? 0.46 : 0.34) * 2 / 3, width * 0.82)

            VStack(spacing: 0) {
                Spacer(minLength: 12)

                HallPortrait(artist, isLarge: true)
                    .overlay { goldFrame }
                    .frame(width: portraitWidth)
                    .scaleEffect(portraitIsIn || reduceMotion ? 1 : 0.94)
                    .opacity(portraitIsIn ? 1 : 0)

                bar(width: width)
                    .padding(.top, 26)
                    .opacity(portraitIsIn ? 1 : 0)
                    .zIndex(1)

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

    private var goldFrame: some View {
        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
            .inset(by: 2)
            .trim(from: 0, to: frameTrim)
            .stroke(HallPortrait.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round))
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

    private var words: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Text(verbatim: artist.name)
                    .planTitle(28)
                    .foregroundStyle(Ink.ink)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(summary)
                    .planFont(15)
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

    private var summary: String {
        switch (progress.total, progress.hasSeries) {
        case (1, false): String(localized: "Tu as vu son seul film.", bundle: .app)
        case (1, true): String(localized: "Tu as vu sa seule série.", bundle: .app)
        case (_, false): String(localized: "Tu as vu ses \(progress.total) films.", bundle: .app)
        case (_, true): String(localized: "Tu as vu ses \(progress.total) titres.", bundle: .app)
        }
    }

    // MARK: - Le déroulé

    private func play() async {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Self.appear) { portraitIsIn = true }
        guard !reduceMotion else { return settle() }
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

    /// L'or, puis les mots. Un toucher y mène tout de suite.
    private func settle() {
        guard !isSettled else { return }
        Haptics.success()
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .timingCurve(0.77, 0, 0.175, 1, duration: 0.8)) {
            frameTrim = 1
        }
        withAnimation(.easeOut(duration: 0.3).delay(reduceMotion ? 0 : 0.35)) { isSettled = true }
    }
}

extension HallCelebrationView {
    /// Douze affiches au plus, prises d'un bout à l'autre de la filmographie :
    /// quatre-vingts films ne font pas durer l'écran quatre-vingts pas.
    init(
        entry: HallEntry, library: [GalleryEntry],
        onShowHall: @escaping () -> Void, onLater: @escaping () -> Void
    ) {
        let paths = Dictionary(library.map { ($0.id, $0.posterPath) }, uniquingKeysWith: { first, _ in first })
        let all = entry.titles.reversed().compactMap { title -> String? in
            title.entryIDs.first.flatMap { paths[$0] ?? nil }
        }
        let step = max(1, Double(all.count) / 12)
        self.init(
            artist: entry.artist,
            progress: ArtistProgress(entry.titles, in: Set(library.map(\.id))),
            posters: (0 ..< min(12, all.count)).map { all[Int(Double($0) * step)] },
            onShowHall: onShowHall,
            onLater: onLater
        )
    }
}

/// Pose une vue par-dessus tout ce qui est à l'écran.
///
/// Le dernier « Vu » se touche souvent sur la page de l'artiste, ouverte en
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
