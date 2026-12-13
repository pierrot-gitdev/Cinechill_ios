//
//  WatchTimeBlock.swift
//  Cinechill_iOS
//

import SwiftUI

/// Les deux teintes du temps passé. Le cyan sort ici de son rôle de point de
/// 5 pt, pour cette fonctionnalité seulement (décision du 14 déc. 2026).
enum WatchInk {
    static let film = Ink.light
    static let series = Color(hex: 0x6F7FC4)
}

/// « Temps passé devant l'écran » : le total, puis la part des films et celle
/// des séries. Le même bloc sur mon profil et sur celui des autres.
struct WatchTimeBlock: View {
    let watch: WatchTime
    var isLoading = false
    var fillFailed = false
    /// `nil` : rien à partager, le lien n'existe pas.
    var onShare: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize

    /// Rien à montrer encore, et un « 0 h » serait faux.
    private var isComputing: Bool {
        isLoading || (watch.totalMinutes == 0 && watch.pendingCount > 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PlanEdge()
                .padding(.bottom, 6)

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Temps passé devant l'écran", bundle: .app)
                    .planLabel()
                    .foregroundStyle(Ink.ink2)
                Spacer(minLength: 0)
                if let onShare {
                    shareLink(onShare)
                }
            }

            if isComputing {
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .fill(Ink.ground2)
                    .frame(width: 220, height: 54)
                    .accessibilityHidden(true)
            } else {
                total
                if watch.totalMinutes > 0 {
                    split
                    legend
                }
            }

            if let note {
                Text(note)
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(Metrics.shift, value: watch)
    }

    private func shareLink(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Partager", bundle: .app)
                .planFont(12)
                .foregroundStyle(Ink.ink2)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                }
                // 44 pt de cible autour d'un lien de 15 pt.
                .contentShape(Rectangle().inset(by: -15))
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
    }

    private var total: some View {
        let duration = WatchDuration(minutes: watch.totalMinutes)
        return HStack(alignment: .firstTextBaseline, spacing: 14) {
            part(duration.main)
            if let rest = duration.rest {
                part(rest)
            }
        }
        // Aux tailles d'accessibilité, on rétrécit plutôt que de couper.
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(duration.spoken)
    }

    private func part(_ part: WatchDuration.Part) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(verbatim: part.value.formatted(.number.locale(AppLanguage.current.locale)))
                .planFont(54, weight: .ultraLight)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(Ink.paper)
            Text(verbatim: part.unit)
                .planFont(19, weight: .light)
                .foregroundStyle(Ink.ink2)
        }
    }

    private var split: some View {
        GeometryReader { proxy in
            let share = Double(watch.movieMinutes) / Double(max(1, watch.totalMinutes))
            let both = watch.movieMinutes > 0 && watch.seriesMinutes > 0
            let width = proxy.size.width - (both ? 2 : 0)
            HStack(spacing: both ? 2 : 0) {
                Rectangle().fill(WatchInk.film).frame(width: width * share)
                Rectangle().fill(WatchInk.series)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var legend: some View {
        let films = legendItem(
            WatchInk.film, String(localized: "Films", bundle: .app), watch.movieMinutes
        )
        let series = legendItem(
            WatchInk.series, String(localized: "Séries", bundle: .app), watch.seriesMinutes
        )
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) { films; series }
        } else {
            HStack { films; Spacer(minLength: 12); series }
        }
    }

    private func legendItem(_ color: Color, _ name: String, _ minutes: Int) -> some View {
        HStack(spacing: 6) {
            Rectangle().fill(color).frame(width: 8, height: 8)
            Text(name).foregroundStyle(Ink.ink2)
            Text(verbatim: WatchDuration.hours(minutes: minutes))
                .fontWeight(.medium)
                .monospacedDigit()
                .foregroundStyle(Ink.ink)
        }
        .planFont(12)
        .accessibilityElement(children: .combine)
    }

    private var note: String? {
        if isLoading { return String(localized: "On additionne les durées de ta galerie.", bundle: .app) }
        if watch.pendingCount > 0 {
            return fillFailed
                ? String(localized: "Des durées manquent encore. On réessaiera à ta prochaine visite.", bundle: .app)
                : String(localized: "On additionne les durées de ta galerie.", bundle: .app)
        }
        if watch.totalMinutes == 0, watch.unknownCount == 0 {
            return String(localized: "Range ton premier film pour lancer le compteur.", bundle: .app)
        }
        switch watch.unknownCount {
        case 0: return nil
        case 1: return String(localized: "1 titre sans durée connue n'est pas compté.", bundle: .app)
        default: return String(localized: "\(watch.unknownCount) titres sans durée connue ne sont pas comptés.", bundle: .app)
        }
    }
}
