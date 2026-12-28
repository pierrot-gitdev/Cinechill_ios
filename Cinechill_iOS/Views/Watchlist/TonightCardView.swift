//
//  TonightCardView.swift
//  Cinechill_iOS
//

import SwiftUI

/// La proposition du soir : un seul film, sa raison, deux issues.
///
/// C'est la pièce qui empêche la watchlist de pourrir. Une liste ne demande
/// jamais rien ; cette carte, si — et « Je le regarde » la fait se vider.
struct TonightCardView<Menu: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    private var isWide: Bool { widthClass.isWide }
    /// Les tailles d'accessibilité empilent ce qui, à côté, écraserait le texte.
    private var isLargeType: Bool { typeSize.isAccessibilitySize }
    let pick: TonightPick
    let platformName: String?
    let budget: TimeBudget
    let onBudget: () -> Void
    let onOpen: () -> Void
    let onWatch: () -> Void
    /// `nil` quand il n'y a rien d'autre à proposer : le bouton disparaît
    /// plutôt que de vibrer sans rien changer.
    let onReject: (() -> Void)?
    /// Les actions de l'appui long, les mêmes que sur les autres affiches.
    @ViewBuilder let menu: Menu

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            header

            HStack(alignment: .top, spacing: isWide ? 22 : 16) {
                Button(action: onOpen) {
                    PosterTile(
                        posterPath: pick.item.entry.posterPath,
                        title: pick.item.entry.title,
                        width: isWide ? 140 : isLargeType ? 76 : 104
                    )
                }
                .buttonStyle(PressableScaleStyle(scale: 0.96))
                .contextMenu { menu }
                .accessibilityActions { menu }

                VStack(alignment: .leading, spacing: 5) {
                    Text(pick.item.entry.title)
                        .planTitle(isWide ? 26 : 22)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)

                    Text(facts)
                        .planFont(11.5)
                        .foregroundStyle(Ink.ink2)

                    // L'échéance passe devant la raison : c'est elle qui fait
                    // proposer ce film plutôt qu'un autre.
                    if let deadline = pick.deadline {
                        Text(deadline.sentence)
                            .planFont(11.5)
                            .monospacedDigit()
                            .foregroundStyle(Ink.warn)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 3)
                    }

                    if let reason = pick.reason {
                        Text(reason)
                            .planFont(11.5)
                            .foregroundStyle(Ink.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, pick.deadline == nil ? 3 : 0)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.top, 6)
            .padding(.bottom, 16)

            actions
                .frame(maxWidth: isWide ? Wide.actions : nil)
                .frame(maxWidth: isWide ? .infinity : nil, alignment: .leading)
                .padding(.bottom, pick.deadline == nil ? 18 : 10)

            // Le film du soir n'a plus de ligne dans la liste : sans ce lien,
            // celui qui part en premier serait le seul qu'on ne puisse garder.
            if pick.deadline != nil {
                WatchlistKeepButton(entry: pick.item.entry)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 12)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// « Ce soir » à gauche, le temps qu'on a à droite : la seule question que
    /// la carte pose, à côté de sa réponse.
    private var header: some View {
        // Côte à côte tant que ça tient, l'un sous l'autre avec un texte agrandi.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                tonightMark
                Spacer(minLength: 0)
                budgetLink
            }
            VStack(alignment: .leading, spacing: 0) {
                tonightMark
                budgetLink
            }
        }
    }

    /// La lumière, pas l'indigo : c'est la seule proposition que l'app te fasse
    /// d'elle-même, donc son accent. Le point seul la porte : l'accent ne
    /// s'écrit jamais en texte.
    private var tonightMark: some View {
        HStack(spacing: 8) {
            PlanLight()
            Text("Ce soir", bundle: .app)
                .planLabel()
                .foregroundStyle(Ink.ink2)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var budgetLink: some View {
        Button(action: onBudget) {
            HStack(spacing: 6) {
                Text(budget == .any
                     ? String(localized: "J'ai le temps", bundle: .app)
                     : String(localized: "J'ai \(budget.label)", bundle: .app))
                    .planFont(13, weight: budget == .any ? .regular : .semibold)
                    .monospacedDigit()
                    .fixedSize()
                Image(systemName: "chevron.down")
                    .planFont(9, weight: .semibold)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(budget == .any ? Ink.ink2 : Ink.ink)
            .frame(minHeight: Metrics.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle())
        .accessibilityHint(String(localized: "Combien de temps ce soir ?", bundle: .app))
    }

    /// Pour une saison, l'épisode à lancer passe devant tout le reste : c'est
    /// lui qu'on propose, pas la série.
    private var facts: String {
        [episodeText, pick.item.runtimeText, platformName, ratingText]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var episodeText: String? {
        guard let season = pick.item.entry.seasonFacts?.season else { return nil }
        return String(localized: "Saison \(season), épisode \(pick.item.entry.episodeToPlay)", bundle: .app)
    }

    /// La note perd son étoile, comme sur la fiche film : c'est la même donnée,
    /// elle ne peut pas s'écrire de deux façons dans la même application.
    private var ratingText: String? {
        guard let rating = pick.item.entry.voteAverage, rating > 0 else { return nil }
        // Dans la langue de l'app : « 7,5 » en français, « 7.5 » en anglais.
        return rating.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.current.locale)) + " / 10"
    }

    private var actions: some View {
        // Côte à côte, puis empilés quand le texte devient très grand :
        // « Pas celui-là » tient dans 118 pt, plus à cette taille.
        let layout = isLargeType
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metrics.gutter))
            : AnyLayout(HStackLayout(spacing: Metrics.gutter))
        return layout {
            PlanButton(title: String(localized: "Je le regarde", bundle: .app), height: Metrics.control, action: onWatch)

            if let onReject {
                PlanSecondaryButton(title: String(localized: "Pas celui-là", bundle: .app), height: Metrics.control, action: onReject)
                    .frame(width: isLargeType ? nil : 118)
            }

            if let trailer = pick.item.trailerURL {
                Button {
                    openURL(trailer)
                } label: {
                    TonightPlayGlyph()
                        .stroke(style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                        .foregroundStyle(Ink.ink)
                        .frame(width: 16, height: 16)
                        .frame(width: 44, height: Metrics.control)
                        .overlay(
                            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                                .strokeBorder(Ink.ruleSet, lineWidth: 1)
                        )
                }
                .buttonStyle(PressableScaleStyle(scale: 0.94))
                .accessibilityLabel(String(localized: "Voir la bande-annonce", bundle: .app))
            }
        }
    }
}

/// La pointe de lecture, ouverte — une flèche pleine serait un second élément
/// plein, ce que la famille d'icônes n'admet pas.
private struct TonightPlayGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
