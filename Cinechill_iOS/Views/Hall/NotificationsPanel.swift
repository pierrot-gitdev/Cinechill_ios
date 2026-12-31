//
//  NotificationsPanel.swift
//  Cinechill_iOS
//

import SwiftUI

/// Le contenu du centre de notifications.
///
/// Le panneau existait déjà dans `AppHeaderView`, avec son état vide écrit en
/// dur : c'était le seul écran de l'app dessiné pour un contenu qui n'existait
/// pas encore. On ne crée donc rien ici — on le remplit.
///
/// Deux types de ligne, un seul gabarit : une recommandation et un nouvel
/// abonné ont la même hauteur et la même grille, seules les actions changent.
/// C'est ce qui permettra d'en ajouter d'autres sans redessiner le panneau.
struct NotificationsPanel: View {
    let onClose: () -> Void
    /// Remonte le film accepté, pour que l'appelant puisse confirmer.
    let onAccepted: (String) -> Void
    /// Ouvre un profil ou une fiche dans la pile de l'onglet. Le panneau
    /// n'a pas de navigation à lui : c'est l'en-tête qui pousse l'écran.
    let onOpen: (NotificationsPanelRoute) -> Void

    @EnvironmentObject private var socialStore: SocialStore

    /// La recommandation en cours de réponse, gardée à sa place le temps de
    /// l'appel : le magasin la retire tout de suite, et la ligne disparaissait
    /// avant que sa réponse (`SocialStore.answeredSuggestions`) ne la remplace.
    @State private var held: [String: Suggestion] = [:]
    @State private var busy: Set<String> = []
    /// Le profil dont on attend la confirmation du blocage.
    @State private var pendingBlock: ReportSubject?
    @State private var reportSubject: ReportSubject?
    /// Le profil qu'on voulait suivre sans avoir encore de pseudo.
    @State private var handleGate: PublicProfile?
    /// Un geste refusé par le serveur : la ligne est restée, on dit pourquoi.
    @State private var errorMessage: String?

    /// Une ligne du panneau. Toutes se rangent ensemble, de la plus récente à
    /// la plus ancienne : une recommandation tranchée garde sa place.
    private enum Entry: Identifiable {
        case pending(Suggestion)
        case answered(AnsweredSuggestion)
        case follower(PublicProfile, since: Date)

        var id: String {
            switch self {
            case .pending(let suggestion): "suggestion-\(suggestion.id)"
            case .answered(let answer): "suggestion-\(answer.id)"
            case .follower(let profile, _): "follower-\(profile.id)"
            }
        }

        var date: Date {
            switch self {
            case .pending(let suggestion): suggestion.createdAt
            case .answered(let answer): answer.createdAt
            case .follower(_, let since): since
            }
        }
    }

    /// Une recommandation de nouveau en attente l'emporte sur la trace d'une
    /// ancienne réponse au même film : c'est elle qu'il faut trancher.
    private var entries: [Entry] {
        let live = socialStore.suggestions
        let answered = socialStore.answeredSuggestions
            .filter { answer in !live.contains { $0.id == answer.id } }
        let kept = held.values.filter { h in
            !live.contains { $0.id == h.id } && !answered.contains { $0.id == h.id }
        }
        let followers = socialStore.recentFollowers.map { profile in
            Entry.follower(profile, since: socialStore.followerSince[profile.id] ?? .distantPast)
        }
        let all = (live + kept).map(Entry.pending) + answered.map(Entry.answered) + followers
        return all.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            // `held` compris : la recommandation qu'on vient d'accepter quitte
            // le magasin avant sa confirmation, et le panneau se disait vide
            // le temps de l'appel.
            if entries.isEmpty {
                emptyState
            } else {
                rows
            }
        }
        .padding(13)
        .frame(width: 320)
        .background(
            Ink.ground,
            in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Ink.ruleSet, lineWidth: 1)
        )
        // Modal pour VoiceOver, et fermé par le geste d'échappement.
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onClose() }
        .blockConfirmation($pendingBlock) { subject in
            Task { await block(subject) }
        }
        .sheet(item: $handleGate) { profile in
            ClaimHandleSheet(onClaimed: { Task { await followBack(profile) } })
                .environmentObject(socialStore)
        }
        .fullScreenCover(item: $reportSubject) { subject in
            ReportSheet(subject: subject)
                .environmentObject(socialStore)
        }
        .alert(
            errorMessage ?? "",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button(String(localized: "OK", bundle: .app), role: .cancel) { errorMessage = nil }
        }
    }

    private var header: some View {
        HStack {
            Text("Notifications", bundle: .app)
                .planTitle(17)
                .foregroundStyle(Ink.ink)
            Spacer()
            Button(action: onClose) {
                NotificationsCloseGlyph()
                    .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .foregroundStyle(Ink.ink3)
                    .frame(width: 12, height: 12)
                    .contentShape(Rectangle().inset(by: -10))
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle().inset(by: -16))
            .accessibilityLabel(String(localized: "Fermer", bundle: .app))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 11) {
            CinechillHallIconView(.salle)
                .frame(width: 30, height: 30)
                .foregroundStyle(Ink.ink3)

            Text("Aucune notification", bundle: .app)
                .planFont(13.5)
                .foregroundStyle(Ink.ink2)
            Text("Les films qu'on te recommande arriveront ici.", bundle: .app)
                .planFont(11.5)
                .foregroundStyle(Ink.ink2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }

    private var rows: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(entries) { entry in
                    switch entry {
                    case .pending(let suggestion):
                        suggestionRow(suggestion)
                    case .answered(let answer):
                        answeredRow(answer)
                    case .follower(let profile, _):
                        followerRow(profile)
                    }
                    Divider()
                }
            }
        }
        .frame(maxHeight: 340)
    }

    // MARK: - Recommandation

    /// Les deux actions occupent leur propre ligne, en pleine largeur.
    ///
    /// Coincées dans la colonne de texte — entre l'avatar et l'affiche — elles
    /// se partageaient la place résiduelle, et « Refuser » disparaissait dès
    /// qu'un titre de film était long ou que le corps de texte grossissait.
    /// Ici leur largeur ne dépend plus de rien, et les cibles passent de ~70
    /// à ~140 points.
    private func suggestionRow(_ suggestion: Suggestion) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 9) {
                // La personne mène à son profil, le film à sa fiche : deux
                // cibles, chacune vers ce qu'elle montre.
                Button {
                    onOpen(.sender(uid: suggestion.fromUid))
                } label: {
                    HStack(alignment: .top, spacing: 9) {
                        HallAvatar(
                            seed: suggestion.fromUid,
                            initial: suggestion.senderInitial,
                            url: suggestion.fromAvatarURL,
                            size: 30
                        )

                        VStack(alignment: .leading, spacing: 3) {
                            (
                                Text(suggestion.fromDisplayName)
                                    .fontWeight(.semibold)
                                + Text(" te recommande", bundle: .app)
                            )
                            .planFont(13)
                            .foregroundStyle(Ink.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                            // Sans année connue, le titre seul : « Titre · — » se lisait
                            // comme une donnée cassée.
                            Text(verbatim: suggestion.item.releaseDate.map { $0.count >= 4 } == true
                                 ? "\(suggestion.item.title) · \(suggestion.item.displayYear)"
                                 : suggestion.item.title)
                                .planFont(11.5)
                                .foregroundStyle(Ink.ink2)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.98))
                .accessibilityHint(String(localized: "Ouvre son profil", bundle: .app))

                Button {
                    onOpen(.item(suggestion.item))
                } label: {
                    PosterTile(
                        posterPath: suggestion.item.posterPath,
                        title: suggestion.item.title,
                        width: 30,
                        cornerRadius: Metrics.radius
                    )
                }
                .buttonStyle(PressableScaleStyle(scale: 0.94))
                .accessibilityLabel(suggestion.item.title)
                .accessibilityHint(String(localized: "Ouvre la fiche", bundle: .app))

                moreMenu(ReportSubject(suggestion: suggestion))
            }

            HStack(spacing: 8) {
                actionButton(String(localized: "Accepter", bundle: .app), isProminent: true, fullWidth: true) {
                    Task { await respond(suggestion, accept: true) }
                }
                actionButton(String(localized: "Refuser", bundle: .app), isProminent: false, fullWidth: true) {
                    Task { await respond(suggestion, accept: false) }
                }
            }
            .opacity(busy.contains(suggestion.id) || isBlocking(suggestion.fromUid) ? 0.4 : 1)
            .disabled(busy.contains(suggestion.id) || isBlocking(suggestion.fromUid))
        }
        .padding(.vertical, 10)
    }

    /// Une recommandation tranchée, gardée 48 heures : ce qu'on a répondu,
    /// et le film, qui ouvre sa fiche.
    private func answeredRow(_ answer: AnsweredSuggestion) -> some View {
        let isAdded = answer.outcome == .added
        return Button {
            onOpen(.item(answer.item))
        } label: {
            HStack(spacing: 9) {
                Group {
                    if isAdded { PlanLight() } else { PlanLightOutline(tint: Ink.ink3) }
                }
                .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 2) {
                    // L'en-tête dit ce qui s'est vraiment passé : « Ajouté » sur
                    // un film déjà vu affirmait le contraire de la ligne d'en dessous.
                    Group {
                        switch answer.outcome {
                        case .added: Text("Ajouté à ta watchlist", bundle: .app)
                        case .alreadySeen: Text("Tu l'avais déjà vu", bundle: .app)
                        case .declined: Text("Recommandation refusée", bundle: .app)
                        }
                    }
                    .planFont(13, weight: .medium)
                    .foregroundStyle(isAdded ? Ink.light : Ink.ink2)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                    Text(verbatim: "\(answer.title) · \(answer.fromDisplayName)")
                        .planFont(11.5)
                        .foregroundStyle(Ink.ink2)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)

                PosterTile(
                    posterPath: answer.posterPath,
                    title: answer.title,
                    width: 30,
                    cornerRadius: Metrics.radius
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.98))
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityHint(String(localized: "Ouvre la fiche", bundle: .app))
        .transition(.opacity)
    }

    // MARK: - Nouvel abonné

    private func followerRow(_ profile: PublicProfile) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Button {
                    onOpen(.profile(profile))
                } label: {
                    HStack(spacing: 9) {
                        HallAvatar(
                            seed: profile.id,
                            initial: profile.initials,
                            url: profile.avatarURL,
                            size: 30
                        )

                        (
                            Text(profile.displayName)
                                .fontWeight(.semibold)
                            + Text(" te suit", bundle: .app)
                        )
                        .planFont(13)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.98))
                .accessibilityHint(String(localized: "Ouvre son profil", bundle: .app))

                moreMenu(ReportSubject(profile: profile))
            }

            // Même gabarit que la recommandation : l'action prend sa propre
            // ligne, sa largeur ne dépend donc pas de celle du nom.
            if !socialStore.isFollowing(profile.id) {
                actionButton(String(localized: "Suivre en retour", bundle: .app), isProminent: false, fullWidth: true) {
                    Haptics.impact(.light)
                    Task { await followBack(profile) }
                }
                // L'attente se voit : le suivi n'est plus optimiste.
                .opacity(busy.contains(profile.id) || isBlocking(profile.id) ? 0.5 : 1)
                .disabled(busy.contains(profile.id) || isBlocking(profile.id))
            }
        }
        .padding(.vertical, 10)
    }

    // MARK: - Bloquer, signaler

    private func isBlocking(_ uid: String) -> Bool {
        socialStore.blocksInFlight.contains(uid)
    }

    /// Un « ⋯ » plutôt qu'un appui long : dans un panneau qu'on ouvre pour
    /// trancher vite, une action cachée sous le doigt ne se trouve pas. Il
    /// tourne pendant le blocage, la ligne part quand le serveur a répondu.
    private func moreMenu(_ subject: ReportSubject) -> some View {
        Menu {
            Button(String(localized: "Signaler", bundle: .app)) {
                reportSubject = subject
            }
            Button(String(localized: "Bloquer", bundle: .app), role: .destructive) {
                pendingBlock = subject
            }
        } label: {
            Group {
                if isBlocking(subject.id) {
                    CinechillSpinner(size: 13)
                } else {
                    HallMoreGlyph(dot: 3)
                        .foregroundStyle(Ink.ink3)
                }
            }
            .frame(width: 24, height: 30)
            .contentShape(Rectangle().inset(by: -7))
        }
        .disabled(isBlocking(subject.id))
        .accessibilityLabel(String(localized: "Options pour \(subject.name)", bundle: .app))
    }

    private func block(_ subject: ReportSubject) async {
        do {
            try await socialStore.block(uid: subject.id)
        } catch {
            report(error)
        }
    }

    private func report(_ error: any Error) {
        if error is CancellationError { return }
        Haptics.warning()
        errorMessage = (error as? LocalizedError)?.errorDescription
            ?? error.localizedDescription
    }

    private func actionButton(
        _ title: String,
        isProminent: Bool,
        fullWidth: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .planFont(12.5, weight: isProminent ? .semibold : .regular)
                // Le libellé ne se replie jamais : mieux vaut le réduire un
                // peu que le voir passer sur deux lignes ou se faire couper.
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(isProminent ? Ink.ground : Ink.ink2)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .padding(.horizontal, fullWidth ? 6 : 12)
                .padding(.vertical, 9)
                .background {
                    if isProminent {
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .fill(Ink.ink)
                    } else {
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .strokeBorder(Ink.ruleSet, lineWidth: 1)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        }
        .buttonStyle(PressableScaleStyle(scale: 0.94))
    }

    // MARK: - Actions

    private func followBack(_ profile: PublicProfile) async {
        guard !busy.contains(profile.id) else { return }
        guard !socialStore.needsHandle(toFollow: profile.id) else {
            handleGate = profile
            return
        }
        busy.insert(profile.id)
        defer { busy.remove(profile.id) }
        do {
            try await socialStore.toggleFollow(uid: profile.id)
        } catch {
            report(error)
        }
    }

    private func respond(_ suggestion: Suggestion, accept: Bool) async {
        guard !busy.contains(suggestion.id) else { return }
        busy.insert(suggestion.id)
        defer { busy.remove(suggestion.id) }

        Haptics.impact(accept ? .medium : .light)
        held[suggestion.id] = suggestion
        let alreadySeen: Bool
        do {
            alreadySeen = try await socialStore.respond(to: suggestion.id, accept: accept)
        } catch {
            // Rien n'a été fait : pas de confirmation. Le magasin a remis la
            // ligne, elle reste à trancher.
            held[suggestion.id] = nil
            report(error)
            return
        }

        // Le magasin a noté la réponse : la ligne tranchée prend la place de
        // la recommandation, et y reste 48 heures.
        _ = withAnimation(.easeOut(duration: 0.2)) { held.removeValue(forKey: suggestion.id) }

        // Vu entretemps par un autre chemin : rien n'entre en watchlist.
        if accept, !alreadySeen { onAccepted(suggestion.item.title) }
    }
}

/// Ce qu'une ligne du panneau ouvre.
enum NotificationsPanelRoute: Hashable, Identifiable {
    /// Un nouvel abonné : son profil est déjà connu.
    case profile(PublicProfile)
    /// L'auteur d'une recommandation : seul son identifiant voyage avec elle.
    case sender(uid: String)
    /// Le film recommandé.
    case item(MediaItem)

    var id: String {
        switch self {
        case .profile(let profile): "profile-\(profile.id)"
        case .sender(let uid): "sender-\(uid)"
        case .item(let item): "item-\(item.id)"
        }
    }
}

/// La croix de fermeture, dans l'écriture de la famille.
private struct NotificationsCloseGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}
