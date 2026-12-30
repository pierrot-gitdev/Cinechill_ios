//
//  OnboardingPages.swift
//  Cinechill_iOS
//

import SwiftUI

// MARK: - Tes goûts d'abord

/// Pourquoi CinéMatch est fermé : il lui faut 50 films vus. Cinquante vraies
/// affiches se rangent sous les yeux, une à une, puis le cadenas s'ouvre : on
/// voit la galerie qu'on va remplir avant de lire le chiffre.
struct OnboardingTastesPage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filled = 0

    private static let target = 50
    private static let columns = 10

    var body: some View {
        // La phrase du seuil se lit sous le compteur. Quand la page ne tient
        // pas (petit écran, texte agrandi), elle passerait sous le bouton :
        // elle monte alors au-dessus des affiches, et la page défile.
        ViewThatFits(in: .vertical) {
            page(thresholdOnTop: false)
            ScrollView { page(thresholdOnTop: true) }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
        }
        .task { await fill() }
    }

    private func page(thresholdOnTop: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingHeading(
                eyebrow: String(localized: "Tes goûts", bundle: .app),
                title: String(localized: "Pour bien te conseiller, on doit savoir ce que tu as déjà vu.", bundle: .app),
                text: String(localized: "C'est ce qui nous permet de te proposer un film à ton goût, que tu n'as pas encore vu.", bundle: .app)
            )

            if thresholdOnTop {
                threshold
                    .padding(.top, 14)
            }

            cells
                .padding(.top, thresholdOnTop ? 24 : 32)
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(verbatim: "\(filled)")
                        .planTitle(30)
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink)
                        .contentTransition(.numericText())
                    Text(filled > 1
                        ? String(localized: "films vus", bundle: .app)
                        : String(localized: "film vu", bundle: .app))
                        .planFont(14)
                        .foregroundStyle(Ink.ink3)
                }
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    OnboardingLockGlyph(isOpen: filled >= Self.target)
                        .stroke(style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
                        .frame(width: 11, height: 13)
                    Text(verbatim: "CinéMatch")
                        .planFont(13.5)
                }
                .foregroundStyle(filled >= Self.target ? Ink.ink : Ink.ink2)
                .animation(.easeOut(duration: 0.2), value: filled >= Self.target)
            }
            .padding(.top, 14)
            // La phrase sous le filet dit le seuil : le compteur, qui défile,
            // n'ajoute rien à la lecture d'écran.
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                if !thresholdOnTop {
                    threshold
                }
                Text("Juste après, on te montre comment les ajouter.", bundle: .app)
                    .planFont(13)
                    .foregroundStyle(Ink.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 14)
            .overlay(alignment: .top) { Rectangle().fill(Ink.rule).frame(height: 1) }
            .padding(.top, 18)
            .padding(.bottom, 16)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 16)
    }

    private var threshold: some View {
        Text("CinéMatch se débloque à partir de \(Self.target) films vus.", bundle: .app)
            .planFont(15)
            .foregroundStyle(Ink.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Dix colonnes, cinq rangées : cinquante affiches miniatures, posées sur
    /// des cases vides. Chaque affiche se charge dès l'ouverture, invisible,
    /// et paraît à son tour : la case s'allume, elle n'attend pas le réseau.
    private var cells: some View {
        let posters = OnboardingFilms.tastePosters
        return VStack(spacing: 3) {
            ForEach(0 ..< Self.target / Self.columns, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(0 ..< Self.columns, id: \.self) { column in
                        let index = row * Self.columns + column
                        let isOn = index < filled
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(Ink.ground2)
                            .aspectRatio(2 / 3, contentMode: .fit)
                            .overlay {
                                if index < posters.count {
                                    PosterImageView(url: posters[index], showsPlaceholder: false)
                                        .opacity(isOn ? 1 : 0)
                                        .scaleEffect(isOn || reduceMotion ? 1 : 0.86)
                                        .animation(
                                            reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.26),
                                            value: isOn
                                        )
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .strokeBorder(Ink.rule, lineWidth: 1)
                                    .opacity(isOn ? 0 : 1)
                            }
                    }
                }
            }
        }
    }

    private func fill() async {
        try? await Task.sleep(for: .milliseconds(500))
        guard !reduceMotion else {
            filled = Self.target
            return
        }
        // Une affiche toutes les 36 millisecondes : 1,8 seconde pour
        // cinquante films. Un peu plus lent que les cases de couleur : on
        // doit pouvoir reconnaître une affiche au passage.
        while filled < Self.target, !Task.isCancelled {
            filled += 1
            try? await Task.sleep(for: .milliseconds(36))
        }
    }
}

/// Le cadenas de CinéMatch : fermé, puis ouvert à cinquante films.
struct OnboardingLockGlyph: Shape {
    var isOpen: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let bodyTop = rect.minY + rect.height * 0.45
        path.addRoundedRect(
            in: CGRect(x: rect.minX, y: bodyTop, width: rect.width, height: rect.maxY - bodyTop),
            cornerSize: CGSize(width: 1.5, height: 1.5)
        )
        let inset = rect.width * 0.22
        let radius = rect.width / 2 - inset
        let arcY = rect.minY + radius
        path.move(to: CGPoint(x: rect.minX + inset, y: bodyTop))
        path.addLine(to: CGPoint(x: rect.minX + inset, y: arcY))
        path.addArc(
            center: CGPoint(x: rect.midX, y: arcY),
            radius: radius,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        // Ouvert, l'anse ne redescend pas dans le corps.
        if !isOpen {
            path.addLine(to: CGPoint(x: rect.maxX - inset, y: bodyTop))
        }
        return path
    }
}

// MARK: - Tes plateformes

/// Les plateformes, demandées ici et non plus dans une feuille à part : c'est
/// une question du parcours, au même rythme que les autres. Chaque toucher
/// est enregistré tout de suite.
struct OnboardingPlatformsPage: View {
    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(MediaCatalog.self) private var catalog
    @State private var loadFailed = false

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                OnboardingHeading(
                    eyebrow: String(localized: "Tes plateformes", bundle: .app),
                    title: String(localized: "Tu regardes sur quelles plateformes ?", bundle: .app),
                    text: String(localized: "On ne te propose que ce que tu peux regarder.", bundle: .app)
                )

                Group {
                    if catalog.platforms.isEmpty, loadFailed {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("Impossible de charger les plateformes.", bundle: .app)
                                .planFont(13)
                                .foregroundStyle(Ink.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Button {
                                Task { await load() }
                            } label: {
                                Text("Réessayer", bundle: .app)
                                    .planLabel()
                                    .foregroundStyle(Ink.ink)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressableScaleStyle())
                        }
                    } else if catalog.platforms.isEmpty {
                        HStack(spacing: 10) {
                            CinechillSpinner(size: 18)
                            Text("Chargement des plateformes…", bundle: .app)
                                .planFont(13)
                                .foregroundStyle(Ink.ink2)
                        }
                    } else {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(catalog.platforms) { platform in
                                tile(platform)
                            }
                        }
                    }
                }
                .padding(.top, 26)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 16)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .task { await load() }
    }

    private func tile(_ platform: StreamingPlatform) -> some View {
        let isOn = libraryStore.preferredPlatformIDs.contains(platform.id)
        let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)

        return Button {
            var selection = libraryStore.preferredPlatformIDs
            if isOn { selection.remove(platform.id) } else { selection.insert(platform.id) }
            libraryStore.setPreferredPlatforms(selection)
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let url = platform.logoURL {
                        PosterImageView(url: url)
                    } else {
                        Ink.ground3
                    }
                }
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))

                Text(platform.name)
                    .planFont(14.5, weight: .semibold)
                    .foregroundStyle(Ink.ink)
                    // Deux lignes : en texte agrandi, sur une demi-largeur,
                    // « Amazon Prime Video » ne tient pas sur une.
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 4)

                PlanLight()
                    .opacity(isOn ? 1 : 0)
                    .scaleEffect(isOn ? 1 : 0.6)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(isOn ? Ink.ground2 : Color.clear, in: shape)
            .overlay(shape.strokeBorder(isOn ? Ink.ink : Ink.ruleSet, lineWidth: 1))
            .contentShape(shape)
            .animation(.easeOut(duration: 0.16), value: isOn)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
        .accessibilityLabel(platform.name)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    private func load() async {
        loadFailed = false
        await catalog.loadIfNeeded()
        loadFailed = catalog.platforms.isEmpty
    }
}
