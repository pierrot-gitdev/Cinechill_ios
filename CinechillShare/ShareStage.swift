//
//  ShareStage.swift
//  CinechillShare
//

import Combine
import SwiftUI
import UIKit

/// L'écran du cadre vide (maquette « B2 », validée par Pierre le 10 décembre
/// 2026) : du collage jusqu'au film trouvé, on ne change pas d'écran.
///
/// Un cadre à la taille d'une affiche attend le lien, devant le mur
/// d'affiches éteint. Le lien collé s'écrit dans le cadre, le mur s'éclaire
/// et accélère pendant la recherche, puis l'affiche du film trouvé se pose
/// dans le cadre, au même endroit. À l'ajout, elle part vers le bas et la
/// confirmation prend l'écran.
struct ShareStage: View {
    @Bindable var model: ShareModel
    let wallPosters: [URL]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var linkFocused: Bool

    @State private var isTyping = false
    @State private var typedLink = ""
    /// Recrée le bouton Coller quand le presse-papiers change ou que l'app
    /// revient au premier plan : il réévalue alors tout de suite ce qu'il
    /// peut coller, au lieu d'attendre son propre rafraîchissement.
    @State private var pasteStamp = 0
    @State private var titleShown = false
    @State private var departed = false
    @State private var outcomeShown = false

    private var isLargeType: Bool { dynamicTypeSize.isAccessibilitySize }

    /// La courbe des entrées : rapide au départ, posée à l'arrivée.
    private static let settle = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.3)
    /// La courbe des mouvements à l'écran (le titre qui se dévoile,
    /// l'affiche qui part).
    private static let travel = Animation.timingCurve(0.77, 0, 0.175, 1, duration: 0.6)
    /// L'affiche qui se pose : un ressort sans rebond.
    private static let land = Animation.spring(response: 0.5, dampingFraction: 1)

    var body: some View {
        GeometryReader { geo in
            let frameSize = Self.frameSize(for: geo.size, largeType: isLargeType)
            let frameTop = ShareMetrics.control + 34

            ZStack(alignment: .top) {
                ShareWall(posters: wallPosters, mood: wallMood)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()

                // Deux bandes de sol ouvrent une fenêtre sur le mur autour
                // du cadre : le texte, en haut et en bas, reste sur du sombre.
                VStack(spacing: 0) {
                    ShareInk.ground.opacity(0.82)
                        .frame(height: max(frameTop - 14, 0))
                    Spacer(minLength: 0)
                    ShareInk.ground.opacity(0.94)
                        .frame(height: max(geo.size.height - frameTop - frameSize.height - 60, 0))
                }
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    topBar
                    frame(size: frameSize, travel: CGSize(width: geo.size.width * 0.3, height: geo.size.height * 0.55))
                        .padding(.top, frameTop - ShareMetrics.control - 6)
                    below
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }

                if case .finished(let outcome) = model.phase {
                    finished(outcome)
                }
            }
        }
        .onChange(of: model.phase, initial: true) { _, phase in react(to: phase) }
        .onChange(of: model.featuredID) { _, _ in replayTitle() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { pasteStamp += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in
            pasteStamp += 1
        }
    }

    // MARK: - Le déroulé

    private var wallMood: ShareWall.Mood {
        switch model.phase {
        case .awaitingLink: .rest
        case .reading: .searching
        default: .focused
        }
    }

    private var showsPoster: Bool {
        switch model.phase {
        case .found, .choosing, .finished: true
        default: false
        }
    }

    private func react(to phase: ShareModel.Phase) {
        switch phase {
        case .choosing:
            replayTitle()
        case .finished:
            withAnimation(reduceMotion ? Self.settle : Self.travel) { departed = true }
            withAnimation(Self.settle.delay(reduceMotion ? 0 : 0.35)) { outcomeShown = true }
        default:
            break
        }
    }

    private func replayTitle() {
        guard !reduceMotion else {
            titleShown = true
            return
        }
        titleShown = false
        withAnimation(Self.travel.delay(0.05)) { titleShown = true }
    }

    /// Le cadre a les proportions d'une affiche (2:3). Il ne prend jamais
    /// plus de 42 % de la hauteur, pour laisser sa place au bouton Coller et
    /// au titre sur un petit écran ou dans la feuille de partage, plus basse.
    /// Aux tailles de texte d'accessibilité, il rétrécit encore.
    private static func frameSize(for size: CGSize, largeType: Bool) -> CGSize {
        let width = min(largeType ? 150 : 220, size.width * 0.56, size.height * 0.42 / 1.5)
        return CGSize(width: max(width, 90), height: max(width, 90) * 1.5)
    }

    // MARK: - La barre

    private var topBar: some View {
        HStack(spacing: 12) {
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
            if model.phase == .choosing, let source = sourceLine {
                Text(verbatim: source)
                    .shareFont(11)
                    .kerning(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(ShareInk.ink3)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, ShareMetrics.margin)
        .padding(.top, 6)
        .animation(Self.settle, value: model.phase)
    }

    private var isFinished: Bool {
        if case .finished = model.phase { return true }
        return false
    }

    /// « TikTok · @cinefille ». Les noms propres et les pseudos ne se
    /// traduisent pas.
    private var sourceLine: String? {
        guard let platform = model.resolution.platformName else { return nil }
        guard let author = model.resolution.author, !author.isEmpty else { return platform }
        return "\(platform) · \(author.hasPrefix("@") ? author : "@\(author)")"
    }

    // MARK: - Le cadre

    private func frame(size: CGSize, travel: CGSize) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: ShareMetrics.radius)
                .fill(ShareInk.ground.opacity(0.72))
                .opacity(showsPoster ? 0 : 1)

            frameBorder
                .opacity(showsPoster ? 0 : 1)

            if model.phase == .awaitingLink {
                invitation
                    .transition(.opacity)
            }

            if model.phase == .reading, let link = model.link {
                linkText(link)
                    .transition(.opacity)
            }

            if showsPoster, let featured = model.featured {
                FramePoster(candidate: featured)
                    .id(featured.id)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(departed && !reduceMotion ? 0.12 : 1, anchor: .bottomTrailing)
        .offset(
            x: departed && !reduceMotion ? travel.width : 0,
            y: departed && !reduceMotion ? travel.height : 0
        )
        .opacity(departed ? 0 : 1)
        .animation(Self.land, value: showsPoster)
        .animation(Self.land, value: model.featuredID)
        .animation(Self.settle, value: model.phase)
    }

    /// Le bord du cadre. Il passe en lumière quand le lien arrive, et
    /// « respire » le temps de la recherche.
    @ViewBuilder
    private var frameBorder: some View {
        let lit = model.phase == .reading
        let border = RoundedRectangle(cornerRadius: ShareMetrics.radius)
            .strokeBorder(lit ? ShareInk.light : ShareInk.ruleSet, lineWidth: 1)
        if lit && !reduceMotion {
            border.phaseAnimator([1.0, 0.35]) { content, level in
                content.opacity(level)
            } animation: { _ in
                .easeInOut(duration: 0.8)
            }
        } else {
            border
        }
    }

    private var invitation: some View {
        VStack(spacing: 12) {
            Text("Colle le lien d'une vidéo TikTok", bundle: .app)
                .shareTitle(isLargeType ? 17 : 21)
                .foregroundStyle(ShareInk.ink)
            Text("On trouve le film dont elle parle", bundle: .app)
                .shareFont(12)
                .foregroundStyle(ShareInk.ink3)
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 22)
        .accessibilityElement(children: .combine)
    }

    /// Le lien collé, en chasse fixe : c'est une adresse, on la lit comme
    /// telle. Sans le préfixe, qui n'apprend rien.
    private func linkText(_ link: URL) -> some View {
        let shown = link.absoluteString
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "www.", with: "")
        return Text(verbatim: shown)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(ShareInk.ink2)
            .lineLimit(3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(16)
            .accessibilityLabel(String(localized: "Lien de la vidéo", bundle: .app))
    }

    // MARK: - Sous le cadre

    @ViewBuilder
    private var below: some View {
        switch model.phase {
        case .awaitingLink:
            pasteFooter
                .transition(.opacity)
        case .reading:
            Text("On cherche le film", bundle: .app)
                .shareFont(17, weight: .light)
                .foregroundStyle(ShareInk.ink)
                .padding(.top, 34)
                .transition(.opacity)
        case .choosing:
            if let featured = model.featured {
                details(featured)
                    .transition(.opacity)
            }
        default:
            Color.clear
        }
    }

    // MARK: - Le collage

    private var pasteFooter: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 16)

            if model.linkRejected {
                Text("Ce lien ne mène pas à TikTok.", bundle: .app)
                    .shareFont(13)
                    .foregroundStyle(ShareInk.warn)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }

            if isTyping {
                typedField
                    .transition(.opacity)
            } else {
                Text("Dans TikTok : Partager, puis Copier le lien", bundle: .app)
                    .shareFont(12)
                    .foregroundStyle(ShareInk.ink3)
                    .multilineTextAlignment(.center)
            }

            // Le bouton du système : lire le presse-papiers par lui ne
            // déclenche pas l'alerte d'autorisation d'iOS. Il attend du
            // texte et non une URL : TikTok copie son lien en texte, et un
            // bouton qui attend une URL restait grisé le temps qu'iOS
            // vérifie que ce texte en était une.
            PasteButton(payloadType: String.self) { strings in
                let text = strings.first ?? ""
                Task { @MainActor in
                    withAnimation(Self.settle) { model.paste(text) }
                }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.roundedRectangle(radius: ShareMetrics.radius))
            .controlSize(.large)
            .tint(ShareInk.paper)
            .id(pasteStamp)

            if !isTyping {
                Button {
                    withAnimation(Self.settle) { isTyping = true }
                    linkFocused = true
                } label: {
                    Text("Taper le lien", bundle: .app)
                        .shareFont(13)
                        .foregroundStyle(ShareInk.ink2)
                        .frame(minHeight: ShareMetrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SharePressStyle())
            }
        }
        .padding(.horizontal, ShareMetrics.margin)
        .padding(.bottom, 16)
        .animation(Self.settle, value: model.linkRejected)
    }

    private var typedField: some View {
        HStack(spacing: 8) {
            TextField(
                "",
                text: $typedLink,
                prompt: Text("Lien de la vidéo", bundle: .app).foregroundStyle(ShareInk.ink3)
            )
            .shareFont(15)
            .foregroundStyle(ShareInk.ink)
            .keyboardType(.URL)
            .textContentType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .focused($linkFocused)
            .onSubmit(submitTyped)
            .onChange(of: typedLink) { _, _ in model.clearRejection() }

            Button(action: submitTyped) {
                Text("Chercher le film", bundle: .app)
                    .shareFont(13, weight: .medium)
                    .foregroundStyle(typedLink.isEmpty ? ShareInk.ink3 : ShareInk.ink)
                    .frame(minHeight: ShareMetrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SharePressStyle())
            .disabled(typedLink.isEmpty)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: ShareMetrics.control)
        .background(ShareInk.ground2, in: RoundedRectangle(cornerRadius: ShareMetrics.radius))
        .overlay {
            RoundedRectangle(cornerRadius: ShareMetrics.radius)
                .strokeBorder(linkFocused ? ShareInk.ruleSet : ShareInk.rule, lineWidth: 1)
        }
    }

    private func submitTyped() {
        linkFocused = false
        withAnimation(Self.settle) { model.paste(typedLink) }
    }

    // MARK: - Le film trouvé

    private func details(_ featured: ShareCandidate) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: featured.title)
                        .shareTitle(isLargeType ? 26 : 30)
                        .foregroundStyle(ShareInk.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .mask(alignment: .leading) {
                            Rectangle().scaleEffect(x: titleShown ? 1 : 0.001, anchor: .leading)
                        }
                        .accessibilityAddTraits(.isHeader)

                    Text(verbatim: detailLine(featured))
                        .shareFont(13)
                        .monospacedDigit()
                        .foregroundStyle(ShareInk.ink2)
                        .padding(.top, 8)
                        .opacity(titleShown ? 1 : 0)
                        .animation(Self.settle.delay(0.3), value: titleShown)

                    Spacer(minLength: 22)

                    if model.addFailed {
                        Text("L'ajout n'a pas marché. Réessaie.", bundle: .app)
                            .shareFont(13)
                            .foregroundStyle(ShareInk.warn)
                            .padding(.bottom, 10)
                    }

                    addButton(featured)

                    others
                        .padding(.top, 18)
                }
                .padding(.horizontal, ShareMetrics.margin)
                .padding(.top, 22)
                .padding(.bottom, 20)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// « 2019 · Film · Cité dans la vidéo ».
    private func detailLine(_ candidate: ShareCandidate) -> String {
        var line = candidate.metaLine
        if candidate.inCaption {
            line += " · " + String(localized: "Cité dans la vidéo", bundle: .app)
        }
        return line
    }

    private func addButton(_ featured: ShareCandidate) -> some View {
        let isAdding = model.addingID == featured.id
        return Button {
            model.add(featured)
        } label: {
            ZStack {
                if isAdding {
                    ProgressView().tint(ShareInk.ground)
                } else {
                    Text("Ajouter à À voir", bundle: .app)
                        .shareFont(16, weight: .medium)
                }
            }
            .foregroundStyle(ShareInk.ground)
            .frame(maxWidth: .infinity, minHeight: ShareMetrics.button)
            .background(ShareInk.paper, in: RoundedRectangle(cornerRadius: ShareMetrics.radius))
        }
        .buttonStyle(SharePressStyle())
        .disabled(model.addingID != nil)
    }

    @ViewBuilder
    private var others: some View {
        let others = model.others
        VStack(alignment: .leading, spacing: 8) {
            if !others.isEmpty {
                Text("Aussi dans la vidéo", bundle: .app)
                    .shareFont(11)
                    .kerning(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(ShareInk.ink3)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    otherPosters(others)
                    searchButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { otherPosters(others) }
                    searchButton
                }
            }
        }
    }

    private func otherPosters(_ others: [ShareCandidate]) -> some View {
        ForEach(others) { candidate in
            Button {
                model.feature(candidate)
            } label: {
                AsyncImage(url: candidate.posterURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ShareInk.ground2
                    }
                }
                .frame(width: 44, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: ShareMetrics.radius))
                .overlay {
                    RoundedRectangle(cornerRadius: ShareMetrics.radius).strokeBorder(ShareInk.rule, lineWidth: 1)
                }
            }
            .buttonStyle(SharePressStyle())
            .disabled(model.addingID != nil)
            .accessibilityLabel("\(candidate.title), \(candidate.metaLine)")
            .accessibilityHint(String(localized: "Le met à la place du film proposé.", bundle: .app))
        }
    }

    private var searchButton: some View {
        Button {
            withAnimation(Self.settle) { model.browse() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .accessibilityHidden(true)
                Text("Chercher", bundle: .app)
                    .shareFont(13)
            }
            .foregroundStyle(ShareInk.ink2)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 66)
            .overlay {
                RoundedRectangle(cornerRadius: ShareMetrics.radius).strokeBorder(ShareInk.rule, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SharePressStyle())
        .disabled(model.addingID != nil)
        .accessibilityHint(String(localized: "Pour chercher un autre film.", bundle: .app))
    }

    // MARK: - Ajouté

    private func finished(_ outcome: ShareOutcome) -> some View {
        ZStack {
            ShareInk.ground
                .opacity(outcomeShown ? 1 : 0)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                ShareLight(tint: outcomeTint(outcome), size: 6)

                Text(verbatim: outcomeTitle(outcome))
                    .shareTitle(isLargeType ? 28 : 34)
                    .foregroundStyle(ShareInk.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
                    .mask(alignment: .leading) {
                        Rectangle().scaleEffect(x: outcomeShown ? 1 : 0.001, anchor: .leading)
                    }
                    .animation(reduceMotion ? nil : Self.travel, value: outcomeShown)
                    .accessibilityAddTraits(.isHeader)

                Text(verbatim: outcomeLine(outcome))
                    .shareFont(15)
                    .foregroundStyle(outcomeTint(outcome))
                    .padding(.top, 12)

                if let detail = outcomeDetail(outcome) {
                    Text(verbatim: detail)
                        .shareFont(14)
                        .foregroundStyle(ShareInk.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }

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
                .padding(.top, 18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShareMetrics.margin)
            .opacity(outcomeShown ? 1 : 0)
            .accessibilityElement(children: .contain)
        }
    }

    private func outcomeTint(_ outcome: ShareOutcome) -> Color {
        if case .alreadySeen = outcome { return ShareInk.ink2 }
        return ShareInk.light
    }

    private func outcomeTitle(_ outcome: ShareOutcome) -> String {
        switch outcome {
        case .added(let title, let season):
            season.map { "\(title) · " + String(localized: "Saison \($0)", bundle: .app) } ?? title
        case .alreadyQueued(let title), .alreadySeen(let title):
            title
        }
    }

    private func outcomeLine(_ outcome: ShareOutcome) -> String {
        switch outcome {
        case .added: String(localized: "Ajouté à À voir", bundle: .app)
        case .alreadyQueued: String(localized: "Déjà dans ta liste", bundle: .app)
        case .alreadySeen: String(localized: "Déjà vu", bundle: .app)
        }
    }

    private func outcomeDetail(_ outcome: ShareOutcome) -> String? {
        let hasVideo = model.resolution.sourceURL != nil
        switch outcome {
        case .added:
            return hasVideo ? String(localized: "Tu le retrouves dans « Vus sur les réseaux », avec le lien de la vidéo.", bundle: .app) : nil
        case .alreadyQueued:
            return hasVideo ? String(localized: "On a gardé le lien de cette vidéo sur sa fiche.", bundle: .app) : nil
        case .alreadySeen:
            return String(localized: "Il est déjà dans ta galerie.", bundle: .app)
        }
    }
}

/// L'affiche posée dans le cadre. Tant que l'image n'est pas là, un aplat
/// porte le titre, pour que le cadre ne soit jamais vide.
private struct FramePoster: View {
    let candidate: ShareCandidate

    var body: some View {
        AsyncImage(url: candidate.largePosterURL, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack(alignment: .bottomLeading) {
                    ShareInk.ground2
                    Text(verbatim: candidate.title)
                        .shareTitle(20)
                        .foregroundStyle(ShareInk.ink)
                        .padding(16)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: ShareMetrics.radius))
        .overlay {
            RoundedRectangle(cornerRadius: ShareMetrics.radius).strokeBorder(ShareInk.rule, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}
