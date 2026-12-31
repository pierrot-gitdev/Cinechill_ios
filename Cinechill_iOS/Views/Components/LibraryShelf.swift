//
//  LibraryShelf.swift
//  Cinechill_iOS
//

import SwiftUI

/// Le titre d'une rangée, son compte, et la flèche quand elle s'ouvre en grand.
struct LibraryShelfHeader: View {
    let title: String
    var subtitle: String?
    let count: Int
    /// À la place du compte seul, « 7 sur 8 ».
    var countText: String?
    var tint: Color = Ink.ink
    var opens = true

    var body: some View {
        // Le sous-titre passe sous le titre quand la ligne ne tient plus.
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            if let subtitle {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        name.fixedSize()
                        note(subtitle)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        name
                        note(subtitle)
                    }
                }
            } else {
                name
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Text(verbatim: countText ?? count.formatted(.number.locale(AppLanguage.current.locale)))
                    .planLabel()
                    .monospacedDigit()
                if opens {
                    Image(systemName: "chevron.right")
                        .planFont(9, weight: .semibold)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(Ink.ink2)
            .fixedSize()
        }
        .frame(minHeight: Metrics.control)
        .padding(.horizontal, Metrics.margin)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var name: some View {
        Text(title)
            .planTitle(17)
            .foregroundStyle(tint)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .planLabel()
            .foregroundStyle(Ink.ink2)
    }
}

/// Les affiches d'une rangée : en ligne, ou en grille.
struct LibraryShelf<Content: View>: View {
    let isGrid: Bool
    let columns: [GridItem]
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content

    var body: some View {
        if isGrid {
            LazyVGrid(columns: columns, spacing: 14) { content }
                .padding(.horizontal, Metrics.margin)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: spacing) { content }
                    .padding(.horizontal, Metrics.margin)
            }
            .scrollClipDisabled()
        }
    }
}

/// Une affiche à largeur fixe dans une rangée, à la largeur de sa colonne dans
/// une grille.
struct LibraryPoster: View {
    let posterPath: String?
    let title: String
    let width: CGFloat?

    var body: some View {
        if let width {
            PosterTile(posterPath: posterPath, title: title, width: width)
        } else {
            PosterFrame(posterPath: posterPath, title: title)
        }
    }
}

/// La coche d'une affiche pendant une sélection.
struct LibrarySelectionMark: View {
    let isOn: Bool

    var body: some View {
        ZStack {
            Circle().fill(isOn ? Ink.paper : Ink.ground.opacity(0.7))
            Circle().strokeBorder(isOn ? Ink.paper : Ink.ink, lineWidth: 1.5)
            if isOn {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold)) // enfermé dans la pastille
                    .foregroundStyle(Ink.ground)
            }
        }
        .frame(width: 24, height: 24)
        .padding(5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .background(Ink.ground.opacity(isOn ? 0.45 : 0))
        .accessibilityHidden(true)
    }
}

/// Rien ne passe les filtres, ou aucun titre ne correspond.
struct LibraryNoMatch: View {
    let isSearching: Bool
    let onReset: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Text(isSearching
                 ? String(localized: "Aucun titre à ce nom", bundle: .app)
                 : String(localized: "Aucun titre avec ce choix", bundle: .app))
                .planTitle(20)
                .foregroundStyle(Ink.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            PlanSecondaryButton(
                title: String(localized: "Tout afficher", bundle: .app), height: Metrics.control, action: onReset
            )
            .frame(maxWidth: 220)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 34)
        .padding(.vertical, 56)
    }
}

// MARK: - Sélection

struct LibrarySelectionAction: Identifiable {
    var id: String { title }
    let title: String
    let icon: String
    var isDestructive = false
    var isEnabled = true
    let run: () -> Void
}

/// Ce qu'on peut faire des titres cochés. Elle prend la place de la barre
/// d'onglets, que `MainTabView` retire pendant ce temps.
struct LibrarySelectionBar: View {
    /// La place que le contenu lui laisse en bas.
    static let clearance: CGFloat = 72

    let count: Int
    let isEverythingSelected: Bool
    let actions: [LibrarySelectionAction]
    let onEverything: () -> Void
    let onDone: () -> Void

    @Environment(\.tabBarClearance) private var tabBarClearance

    var body: some View {
        VStack(spacing: 2) {
            // Le compte passe au-dessus quand les deux boutons ne tiennent plus
            // à côté : petit écran, texte agrandi.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    countText.fixedSize()
                    Spacer(minLength: 0)
                    links
                }
                VStack(alignment: .leading, spacing: 0) {
                    countText
                    HStack(spacing: 14) {
                        links
                        Spacer(minLength: 0)
                    }
                }
            }

            HStack(alignment: .top, spacing: 8) {
                ForEach(actions) { action in
                    let isReady = count > 0 && action.isEnabled
                    Button(action: action.run) {
                        VStack(spacing: 6) {
                            Image(systemName: action.icon)
                                .font(.system(size: 18, weight: .regular)) // une icône d'outil garde sa taille
                                .frame(height: 22)
                                .accessibilityHidden(true)
                            Text(action.title)
                                .planFont(12)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(action.isDestructive ? Ink.warn : Ink.ink)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .top)
                        .contentShape(Rectangle())
                        .opacity(isReady ? 1 : 0.35)
                    }
                    .buttonStyle(PressableScaleStyle(scale: 0.96))
                    .disabled(!isReady)
                }
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .wideColumn(Wide.reading, alignment: .center)
        .background(alignment: .top) {
            Ink.ground2
                .overlay(alignment: .top) { PlanEdge(tint: Ink.ruleSet) }
                .padding(.bottom, -(tabBarClearance + 80))
        }
        // L'onglet réserve encore la place de sa barre : la sélection descend
        // la prendre.
        .offset(y: tabBarClearance)
        .accessibilityElement(children: .contain)
    }

    private var countText: some View {
        Text(count == 0
             ? String(localized: "Touche les affiches", bundle: .app)
             : String(localized: "\(count) sélectionnés", bundle: .app))
            .planFont(14)
            .monospacedDigit()
            .foregroundStyle(Ink.ink)
    }

    @ViewBuilder
    private var links: some View {
        SearchTextLink(
            title: isEverythingSelected
                ? String(localized: "Tout décocher", bundle: .app)
                : String(localized: "Tout cocher", bundle: .app),
            action: onEverything
        )
        SearchTextLink(title: String(localized: "Terminé", bundle: .app), action: onDone)
    }
}
