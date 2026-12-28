//
//  GallerySignatureView.swift
//  Cinechill_iOS
//

import SwiftUI

/// La carte d'identité de la collection : de quoi se reconnaître en trois
/// secondes, sans basculer dans le tableau de bord.
struct GallerySignatureView: View {
    let signature: GallerySignature
    /// Le temps passé devant l'écran. 0 tant qu'on ne le connaît pas.
    var watchMinutes = 0
    var selectedGenres: Set<Int> = []
    /// Un toucher sur un genre ne garde que ses films, un second les rend tous.
    var onGenre: (Int) -> Void = { _ in }
    var onOthers: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            countRow
            compositionRow

            if !signature.shares.isEmpty {
                genreBar
                    .padding(.top, 2)
                legend
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 14)
    }

    private var countRow: some View {
        // Sur une ligne tant qu'elle tient ; avec un texte agrandi ou en
        // anglais sur un petit écran, le « ce mois » passe dessous.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                countHead
                Spacer(minLength: 0)
                monthMark
            }
            VStack(alignment: .leading, spacing: 6) {
                countHead
                monthMark
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(countAccessibilityLabel)
    }

    /// Deux morceaux plutôt qu'une phrase : VoiceOver lisait « 1 films vus,
    /// dont 0 ce mois ». Le total porte son pluriel, et le mois ne se dit
    /// que s'il compte quelque chose.
    private var countAccessibilityLabel: String {
        let total = signature.hasSeasons
            ? String(localized: "\(signature.total) vus", bundle: .app)
            : String(localized: "\(signature.total) films vus", bundle: .app)
        guard signature.addedThisMonth > 0 else { return total }
        return total + ", " + String(localized: "dont \(signature.addedThisMonth) ce mois", bundle: .app)
    }

    private var countHead: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(verbatim: signature.total.formatted(.number.locale(AppLanguage.current.locale)))
                .planTitle(38)
                .monospacedDigit()
                .foregroundStyle(Ink.ink)
                .contentTransition(.numericText())

            Text(countLabel)
                .planLabel()
                .foregroundStyle(Ink.ink2)
                .fixedSize()
        }
    }

    /// Ce qui vient d'entrer s'allume — le même signe que partout, plutôt
    /// qu'une pastille verte qui n'appartenait à rien.
    @ViewBuilder
    private var monthMark: some View {
        if signature.addedThisMonth > 0 {
            HStack(spacing: 7) {
                PlanLight()
                Text(String(localized: "+\(signature.addedThisMonth) ce mois", bundle: .app))
                    .planLabel()
                    .monospacedDigit()
                    .foregroundStyle(Ink.light)
                    .fixedSize()
            }
        }
    }

    /// « 130 films · 12 séries · 18 j 3 h devant l'écran ». Le détail n'apparaît
    /// qu'avec des séries, le temps que si on le connaît.
    @ViewBuilder
    private var compositionRow: some View {
        let duration = WatchDuration(minutes: watchMinutes)
        let kinds = signature.hasSeasons ? [
            String(localized: "\(signature.films) films", bundle: .app, locale: AppLanguage.current.locale),
            String(localized: "\(signature.series) séries", bundle: .app, locale: AppLanguage.current.locale),
        ] : []
        let time = watchMinutes > 0
            ? [String(localized: "\(duration.compact) devant l'écran", bundle: .app)] : []
        let spokenTime = watchMinutes > 0
            ? [String(localized: "\(duration.spoken) devant l'écran", bundle: .app)] : []
        if !(kinds + time).isEmpty {
            Text(verbatim: (kinds + time).joined(separator: " · "))
                .planFont(12)
                .monospacedDigit()
                .foregroundStyle(Ink.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .accessibilityLabel((kinds + spokenTime).joined(separator: ", "))
        }
    }

    /// « films vus » tant qu'il n'y a que des films ; « vus » dès qu'une saison
    /// s'y mêle, le détail venant juste dessous.
    private var countLabel: String {
        if signature.hasSeasons {
            return signature.total > 1 ? String(localized: "vus", bundle: .app) : String(localized: "vu", bundle: .app)
        }
        return signature.total > 1
            ? String(localized: "films vus", bundle: .app)
            : String(localized: "film vu", bundle: .app)
    }

    private func isDimmed(_ share: GenreShare) -> Bool {
        !selectedGenres.isEmpty && !selectedGenres.contains(share.id)
    }

    private func choose(_ share: GenreShare) {
        if share.id == -1 { onOthers() } else { onGenre(share.id) }
    }

    /// Une seule ligne proportionnelle plutôt qu'un camembert : la comparaison
    /// de longueurs est immédiate, celle d'angles ne l'est jamais. Chaque part
    /// se touche sur 44 pt de haut.
    private var genreBar: some View {
        GeometryReader { proxy in
            let gaps = 2 * CGFloat(max(0, signature.shares.count - 1))
            HStack(spacing: 2) {
                ForEach(signature.shares) { share in
                    Button { choose(share) } label: {
                        Rectangle()
                            .fill(share.color)
                            .frame(height: 12)
                            .opacity(isDimmed(share) ? 0.3 : 1)
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(width: max(2, (proxy.size.width - gaps) * share.share))
                    .accessibilityLabel("\(share.name), \(share.percentText)")
                    .accessibilityHint(share.id == -1
                        ? String(localized: "Ouvre les filtres", bundle: .app)
                        : String(localized: "Ne montre que ce genre", bundle: .app))
                    .accessibilityAddTraits(selectedGenres.contains(share.id) ? .isSelected : [])
                }
            }
        }
        .frame(height: Metrics.control)
        .animation(Metrics.shift, value: selectedGenres)
    }

    /// Les trois premiers, à toucher aussi : une part de 4 % se vise mal.
    private var legend: some View {
        FlowLayout(spacing: 14) {
            ForEach(signature.shares.filter { $0.id != -1 }.prefix(3)) { share in
                Button { choose(share) } label: {
                    HStack(spacing: 6) {
                        Rectangle()
                            .fill(share.color)
                            .frame(width: 7, height: 7)
                        Text(share.name)
                            .foregroundStyle(selectedGenres.contains(share.id) ? Ink.ink : Ink.ink2)
                        Text(share.percentText)
                            .monospacedDigit()
                            .foregroundStyle(Ink.ink)
                    }
                    .planFont(12, weight: selectedGenres.contains(share.id) ? .semibold : .regular)
                    .opacity(isDimmed(share) ? 0.5 : 1)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.96))
            }
        }
        .padding(.top, -8)
        // La barre porte déjà les mêmes genres pour VoiceOver.
        .accessibilityHidden(true)
    }
}

#Preview {
    GallerySignatureView(
        signature: GallerySignature(
            total: 142,
            addedThisMonth: 18,
            shares: [
                GenreShare(id: 28, name: "Action", share: 0.24, colorIndex: 0),
                GenreShare(id: 18, name: "Drame", share: 0.19, colorIndex: 1),
                GenreShare(id: 878, name: "Science-fiction", share: 0.15, colorIndex: 2),
                GenreShare(id: 53, name: "Thriller", share: 0.12, colorIndex: 3),
                GenreShare(id: 35, name: "Comédie", share: 0.09, colorIndex: 4),
                GenreShare(id: -1, name: "Autres", share: 0.21, colorIndex: -1),
            ]
        )
    )
}
