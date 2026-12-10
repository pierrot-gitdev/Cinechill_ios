//
//  ShareView.swift
//  CinechillShare
//

import SwiftUI

/// La feuille « Partager vers Cinechill ».
///
/// Un seul écran, qui change d'état sur place : lecture de la vidéo, choix du
/// film, confirmation. La recherche reste toujours visible, parce que la
/// légende ne nomme souvent pas le film : quand la liste se trompe, le champ
/// est déjà là.
struct ShareView: View {
    @Bindable var model: ShareModel

    @FocusState private var searchFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isLargeType: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            Group {
                switch model.phase {
                case .reading:
                    reading
                case .signedOut:
                    signedOut
                case .notTikTok:
                    notTikTok
                case .choosing:
                    choosing
                case .finished(let outcome):
                    finished(outcome)
                case .failed:
                    failed
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity)
        }
        .animation(ShareMetrics.shift, value: model.phase)
        .background(ShareInk.ground)
        .preferredColorScheme(.dark)
        .tint(ShareInk.light)
    }

    // MARK: - La barre

    private var topBar: some View {
        HStack {
            if !isFinished {
                Button {
                    model.cancel()
                } label: {
                    Text("Annuler", bundle: .app)
                        .shareFont(14)
                        .foregroundStyle(ShareInk.ink2)
                        .frame(minHeight: ShareMetrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SharePressStyle())
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShareMetrics.margin)
        .padding(.top, 6)
    }

    private var isFinished: Bool {
        if case .finished = model.phase { return true }
        return false
    }

    // MARK: - Lecture

    private var reading: some View {
        VStack(alignment: .leading, spacing: 14) {
            ProgressView()
                .tint(ShareInk.ink2)
            Text("On lit la vidéo.", bundle: .app)
                .shareFont(14)
                .foregroundStyle(ShareInk.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ShareMetrics.margin)
        .padding(.top, 28)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Choix

    private var choosing: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Choisis le film", bundle: .app)
                    .shareTitle()
                    .foregroundStyle(ShareInk.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 10)

                if let caption = model.resolution.caption {
                    captionBlock(caption)
                        .padding(.top, 12)
                }

                if !model.resolution.analysis.isEmpty {
                    analysisBlock
                        .padding(.top, 12)
                }

                searchField
                    .padding(.top, 20)

                list
                    .padding(.top, 8)
            }
            .padding(.horizontal, ShareMetrics.margin)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            // Rien à proposer : le champ prend la main tout de suite.
            if model.resolution.candidates.isEmpty { searchFocused = true }
        }
    }

    /// La légende telle qu'on l'a lue, pour que l'on comprenne d'où viennent
    /// les propositions. La source se lit dessous, jamais au-dessus du titre.
    private func captionBlock(_ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: caption)
                .shareFont(13)
                .foregroundStyle(ShareInk.ink2)
                .lineLimit(isLargeType ? 6 : 3)
                .fixedSize(horizontal: false, vertical: true)

            if let source = sourceLine {
                Text(verbatim: source)
                    .shareFont(11)
                    .foregroundStyle(ShareInk.ink3)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Ce que l'analyse a lu et entendu. Sans ça, une proposition fausse
    /// resterait inexplicable : on voit ici si le titre a été mal lu, mal
    /// entendu, ou n'apparaissait nulle part.
    private var analysisBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let screenText = model.resolution.analysis.screenText {
                analysisLine(
                    label: String(localized: "Écrit sur la vidéo :", bundle: .app),
                    text: screenText.replacingOccurrences(of: "\n", with: " · ")
                )
            }
            if let speech = model.resolution.analysis.speech {
                analysisLine(label: String(localized: "Entendu :", bundle: .app), text: speech)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func analysisLine(label: String, text: String) -> some View {
        (Text(verbatim: label + " ").foregroundStyle(ShareInk.ink3)
            + Text(verbatim: text).foregroundStyle(ShareInk.ink2))
            .shareFont(12)
            .lineLimit(isLargeType ? 8 : 4)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// « TikTok · @cinefille ». Les noms propres et les pseudos ne se
    /// traduisent pas.
    private var sourceLine: String? {
        guard let platform = model.resolution.platformName else { return nil }
        guard let author = model.resolution.author, !author.isEmpty else { return platform }
        return "\(platform) · \(author.hasPrefix("@") ? author : "@\(author)")"
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(ShareInk.ink3)
                .accessibilityHidden(true)

            TextField(
                "",
                text: $model.query,
                prompt: Text("Chercher un titre", bundle: .app).foregroundStyle(ShareInk.ink3)
            )
            .shareFont(15)
            .foregroundStyle(ShareInk.ink)
            .focused($searchFocused)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)

            if model.isSearching {
                ProgressView()
                    .controlSize(.small)
                    .tint(ShareInk.ink2)
            } else if !model.query.isEmpty {
                Button {
                    model.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(ShareInk.ink3)
                        .frame(width: ShareMetrics.control, height: ShareMetrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Effacer", bundle: .app))
                .padding(.trailing, -12)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 12)
        .frame(minHeight: ShareMetrics.control)
        .background(ShareInk.ground2, in: RoundedRectangle(cornerRadius: ShareMetrics.radius))
        .overlay {
            RoundedRectangle(cornerRadius: ShareMetrics.radius)
                .strokeBorder(searchFocused ? ShareInk.ruleSet : ShareInk.rule, lineWidth: 1)
        }
    }

    @ViewBuilder
    private var list: some View {
        let candidates = model.shownCandidates

        if model.addFailed {
            notice(String(localized: "L'ajout n'a pas marché. Réessaie.", bundle: .app), tint: ShareInk.warn)
        }

        if candidates.isEmpty {
            if model.isQuerying {
                if model.searchFailed {
                    notice(String(localized: "On n'arrive pas à joindre le serveur. Vérifie ta connexion internet.", bundle: .app), tint: ShareInk.warn)
                } else if !model.isSearching {
                    notice(String(localized: "Aucun titre ne correspond.", bundle: .app), tint: ShareInk.ink2)
                }
            } else {
                notice(String(localized: "On n'a pas trouvé de titre dans la légende. Tape-le dans le champ.", bundle: .app), tint: ShareInk.ink2)
            }
        } else {
            LazyVStack(spacing: 0) {
                ForEach(candidates) { candidate in
                    row(candidate)
                    Rectangle().fill(ShareInk.rule).frame(height: 1)
                }
            }
        }
    }

    private func notice(_ text: String, tint: Color) -> some View {
        Text(verbatim: text)
            .shareFont(13)
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
    }

    private func row(_ candidate: ShareCandidate) -> some View {
        let isAdding = model.addingID == candidate.id
        let isLocked = model.addingID != nil && !isAdding

        return Button {
            searchFocused = false
            model.add(candidate)
        } label: {
            HStack(spacing: 14) {
                poster(candidate)

                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: candidate.title)
                        .shareFont(15)
                        .foregroundStyle(ShareInk.ink)
                        .lineLimit(isLargeType ? 4 : 2)
                        .multilineTextAlignment(.leading)

                    Text(verbatim: metaLine(candidate))
                        .shareFont(11.5)
                        .monospacedDigit()
                        .foregroundStyle(ShareInk.ink2)
                        .lineLimit(isLargeType ? 2 : 1)

                    if candidate.inCaption, !model.isQuerying {
                        HStack(spacing: 6) {
                            ShareLight(size: 4)
                            Text("Dans la légende", bundle: .app)
                                .shareFont(11)
                                .foregroundStyle(ShareInk.light)
                        }
                        .padding(.top, 1)
                    }

                    // Aux tailles d'accessibilité, l'action passe sous le
                    // titre : à droite, elle lui laissait trois lettres.
                    if isLargeType {
                        addLabel(isAdding: isAdding)
                            .padding(.top, 6)
                    }
                }

                Spacer(minLength: 8)

                if !isLargeType {
                    addLabel(isAdding: isAdding)
                }
            }
            .padding(.vertical, 12)
            .frame(minHeight: 84)
            .contentShape(Rectangle())
        }
        .buttonStyle(SharePressStyle())
        .disabled(model.addingID != nil)
        .opacity(isLocked ? 0.4 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(candidate))
        .accessibilityHint(String(localized: "Ajoute ce titre à ta liste.", bundle: .app))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func addLabel(isAdding: Bool) -> some View {
        if isAdding {
            ProgressView()
                .tint(ShareInk.ink2)
        } else {
            Text("Ajouter", bundle: .app)
                .shareFont(13, weight: .medium)
                .foregroundStyle(ShareInk.ink)
                .fixedSize()
        }
    }

    private func poster(_ candidate: ShareCandidate) -> some View {
        AsyncImage(url: candidate.posterURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ShareInk.ground2
            }
        }
        .frame(width: 40, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay {
            RoundedRectangle(cornerRadius: 2).strokeBorder(ShareInk.rule, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }

    /// « 2019 · Film », « Série · 3 saisons ». L'année manque parfois chez
    /// TMDB : la ligne garde alors le seul format.
    private func metaLine(_ candidate: ShareCandidate) -> String {
        var parts: [String] = []
        if let year = candidate.year { parts.append(year) }
        if candidate.isSeries {
            parts.append(String(localized: "Série", bundle: .app))
            if let count = candidate.seasonCount, count > 0 {
                parts.append(count == 1
                    ? String(localized: "1 saison", bundle: .app)
                    : String(localized: "\(count) saisons", bundle: .app))
            }
        } else {
            parts.append(String(localized: "Film", bundle: .app))
        }
        return parts.joined(separator: " · ")
    }

    private func accessibilityLabel(_ candidate: ShareCandidate) -> String {
        var label = "\(candidate.title), \(metaLine(candidate))"
        if candidate.inCaption, !model.isQuerying {
            label += ", " + String(localized: "Dans la légende", bundle: .app)
        }
        return label
    }

    // MARK: - Confirmation

    private func finished(_ outcome: ShareOutcome) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ShareLight(tint: outcomeTint(outcome), size: 6)
                .padding(.bottom, 6)

            Text(verbatim: outcomeTitle(outcome))
                .shareTitle()
                .foregroundStyle(ShareInk.ink)
                .accessibilityAddTraits(.isHeader)

            Text(verbatim: outcomeDetail(outcome))
                .shareFont(14)
                .foregroundStyle(ShareInk.ink2)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                model.close()
            } label: {
                Text("Fermer", bundle: .app)
                    .shareFont(14)
                    .foregroundStyle(ShareInk.ink2)
                    .frame(minHeight: ShareMetrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SharePressStyle())
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ShareMetrics.margin)
        .padding(.top, 28)
    }

    private func outcomeTint(_ outcome: ShareOutcome) -> Color {
        if case .alreadySeen = outcome { return ShareInk.ink3 }
        return ShareInk.light
    }

    private func outcomeTitle(_ outcome: ShareOutcome) -> String {
        switch outcome {
        case .added: String(localized: "Ajouté à ta liste", bundle: .app)
        case .alreadyQueued: String(localized: "Déjà dans ta liste", bundle: .app)
        case .alreadySeen: String(localized: "Déjà vu", bundle: .app)
        }
    }

    private func outcomeDetail(_ outcome: ShareOutcome) -> String {
        let hasVideo = model.resolution.sourceURL != nil
        switch outcome {
        case .added(let title, let season):
            let name = season.map { "\(title) · " + String(localized: "Saison \($0)", bundle: .app) } ?? title
            return hasVideo
                ? String(localized: "\(name). Tu le retrouves dans « Vus sur les réseaux ».", bundle: .app)
                : "\(name)."
        case .alreadyQueued(let title):
            return hasVideo
                ? String(localized: "\(title). On a gardé le lien de cette vidéo sur sa fiche.", bundle: .app)
                : "\(title)."
        case .alreadySeen(let title):
            return String(localized: "\(title) est déjà dans ta galerie.", bundle: .app)
        }
    }

    // MARK: - Sans session, sans réseau

    private var signedOut: some View {
        message(
            title: String(localized: "Connecte-toi d'abord", bundle: .app),
            detail: String(localized: "Ouvre Cinechill et connecte-toi, puis partage la vidéo à nouveau.", bundle: .app),
            retries: false
        )
    }

    private var notTikTok: some View {
        message(
            title: String(localized: "Ce n'est pas une vidéo TikTok", bundle: .app),
            detail: String(localized: "Pour l'instant, on ne lit que les vidéos TikTok.", bundle: .app),
            retries: false
        )
    }

    private var failed: some View {
        message(
            title: String(localized: "Pas de connexion", bundle: .app),
            detail: String(localized: "On n'arrive pas à joindre le serveur. Vérifie ta connexion internet.", bundle: .app),
            retries: true
        )
    }

    private func message(title: String, detail: String, retries: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title)
                .shareTitle()
                .foregroundStyle(ShareInk.ink)
                .accessibilityAddTraits(.isHeader)

            Text(verbatim: detail)
                .shareFont(14)
                .foregroundStyle(ShareInk.ink2)
                .fixedSize(horizontal: false, vertical: true)

            if retries {
                Button {
                    model.retry()
                } label: {
                    Text("Réessayer", bundle: .app)
                        .shareFont(15, weight: .medium)
                        .foregroundStyle(ShareInk.ground)
                        .frame(maxWidth: .infinity, minHeight: ShareMetrics.button)
                        .background(ShareInk.ink, in: RoundedRectangle(cornerRadius: ShareMetrics.radius))
                }
                .buttonStyle(SharePressStyle())
                .padding(.top, 18)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ShareMetrics.margin)
        .padding(.top, 28)
    }
}

#if DEBUG
// MARK: - Aperçus : pire cas et vide

private enum SharePreviewData {
    static let worst = ShareResolution(
        platform: "tiktok",
        sourceURL: "https://www.tiktok.com/@la_cinephile/video/7400000000000000000",
        author: "la_cinéphile_du_dimanche_soir_qui_a_un_pseudo_beaucoup_trop_long",
        caption: "Les 3 films que j'aurais aimé découvrir plus tôt 🎬 « Portrait de la jeune fille en feu », Incendies et Les Garçons et Guillaume, à table ! Dis-moi en commentaire lequel tu as préféré, j'ai besoin de savoir #cinema #filmfrancais #pourtoi",
        analysis: VideoAnalysis(
            screenText: "LES 3 FILMS QUE J'AURAIS AIMÉ VOIR PLUS TÔT\n1. Portrait de la jeune fille en feu\n2. Incendies",
            speech: "alors le premier c'est Portrait de la jeune fille en feu de Céline Sciamma, ensuite il y a Incendies de Denis Villeneuve, et le dernier, franchement, Les Garçons et Guillaume, à table !"
        ),
        candidates: [
            ShareCandidate(tmdbId: 1, isSeries: false, title: "Portrait de la jeune fille en feu", posterPath: nil, overview: nil, voteAverage: 8.1, genreIds: [18], releaseDate: "2019-09-18", seasonCount: nil, inCaption: true),
            ShareCandidate(tmdbId: 2, isSeries: false, title: "Les Garçons et Guillaume, à table ! Une comédie au titre interminable", posterPath: nil, overview: nil, voteAverage: nil, genreIds: [], releaseDate: nil, seasonCount: nil, inCaption: true),
            ShareCandidate(tmdbId: 3, isSeries: true, title: "Incendies", posterPath: nil, overview: nil, voteAverage: nil, genreIds: [], releaseDate: "2011-01-01", seasonCount: 1, inCaption: false),
            ShareCandidate(tmdbId: 4, isSeries: true, title: "É", posterPath: nil, overview: nil, voteAverage: nil, genreIds: [], releaseDate: nil, seasonCount: 0, inCaption: false),
        ]
    )
}

#Preview("Pire cas") {
    ShareView(model: ShareModel(preview: SharePreviewData.worst, phase: .choosing))
}

#Preview("Pire cas, texte AX5") {
    ShareView(model: ShareModel(preview: SharePreviewData.worst, phase: .choosing))
        .dynamicTypeSize(.accessibility5)
}

#Preview("Vide") {
    ShareView(model: ShareModel(preview: .empty, phase: .choosing))
}

#Preview("Ajouté") {
    ShareView(model: ShareModel(
        preview: SharePreviewData.worst,
        phase: .finished(.added(title: "Les Garçons et Guillaume, à table !", season: nil))
    ))
}

#Preview("Pas TikTok") {
    ShareView(model: ShareModel(preview: .empty, phase: .notTikTok))
}

#Preview("Sans session") {
    ShareView(model: ShareModel(preview: .empty, phase: .signedOut))
}
#endif
