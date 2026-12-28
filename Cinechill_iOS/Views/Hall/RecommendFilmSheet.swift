//
//  RecommendFilmSheet.swift
//  Cinechill_iOS
//

import SwiftUI

/// Recommander un film à quelqu'un, depuis son profil.
///
/// Le parcours inverse de `SuggestionComposerSheet` : la personne est déjà
/// choisie, on choisit le film. Seuls les films de sa galerie se proposent,
/// parce que le serveur n'accepte de recommandation que pour un film vu ; les
/// coups de cœur passent en tête, ce sont ceux qu'on a le plus envie de faire
/// voir.
///
/// Les films qu'elle a déjà vus restent dans la liste, en gris et à part : on
/// les cherche, on comprend tout de suite, et on ne peut pas les envoyer. La
/// liste attend cette réponse avant de s'afficher, pour que rien ne change de
/// place sous le doigt.
///
/// Un seul film à la fois : on recommande un film à quelqu'un, pas une liste.
struct RecommendFilmSheet: View {
    let profile: PublicProfile
    /// Rapporte ce qui s'est réellement passé, pour le bandeau du profil.
    let onSent: (SuggestionOutcome) -> Void

    @EnvironmentObject private var libraryStore: LibraryStore
    @EnvironmentObject private var socialStore: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var filter = ""
    @State private var selectedID: String?
    @State private var isSending = false
    @State private var friend = FriendFilms()
    @State private var reading: Reading = .loading
    @State private var notice: (title: String, detail: String?)?

    private enum Reading { case loading, done, failed }

    /// Les coups de cœur d'abord, puis le plus récent : l'ordre dans lequel
    /// on pense à un film qu'on veut faire voir.
    private var films: [GalleryEntry] {
        libraryStore.galleryFilms
            .filter { !$0.isDisliked }
            .sorted {
                if $0.isLoved != $1.isLoved { return $0.isLoved }
                return $0.addedAt > $1.addedAt
            }
    }

    private var filtered: [GalleryEntry] {
        let needle = SocialStore.normalize(filter)
        guard !needle.isEmpty else { return films }
        return films.filter { SocialStore.normalize($0.title).contains(needle) }
    }

    private var selected: GalleryEntry? {
        films.first { $0.id == selectedID }
    }

    private var seenCount: Int { films.count { friend.seen.contains($0.id) } }
    private var hasSeenAll: Bool { reading == .done && seenCount == films.count }

    var body: some View {
        NavigationStack {
            Group {
                if films.isEmpty {
                    HallEmptyState(
                        icon: .recommander,
                        title: String(localized: "Ta galerie est vide", bundle: .app),
                        message: String(localized: "Ajoute les films que tu as vus pour pouvoir les recommander.", bundle: .app)
                    )
                } else if hasSeenAll {
                    HallEmptyState(
                        icon: .recommander,
                        title: String(localized: "\(profile.displayName) a déjà vu tous tes films", bundle: .app),
                        message: String(localized: "Quand tu ajouteras un film à ta galerie, tu pourras le lui recommander.", bundle: .app)
                    )
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { PlanGround().ignoresSafeArea() }
            .safeAreaInset(edge: .top) {
                PlanHeader(String(localized: "Recommander un film", bundle: .app), leading: .back)
            }
            .safeAreaInset(edge: .bottom) {
                if !films.isEmpty, reading != .loading, !hasSeenAll { sendBar }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task { await readFriend() }
    }

    private func readFriend() async {
        reading = .loading
        do {
            #if DEBUG
            if let fixture = DebugFixtures.friendFilms(among: films.map(\.id)) {
                friend = fixture
            } else {
                friend = try await socialStore.friendFilms(uid: profile.id)
            }
            #else
            friend = try await socialStore.friendFilms(uid: profile.id)
            #endif
            reading = .done
        } catch is CancellationError {
            return
        } catch {
            // Le serveur vérifie encore à l'envoi : on peut choisir quand même.
            reading = .failed
        }
    }

    // MARK: - Contenu

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header

                if reading == .loading {
                    CinechillSpinner(size: 26)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 70)
                        .accessibilityLabel(String(localized: "Chargement…", bundle: .app))
                } else {
                    if films.count > 8 {
                        HallSearchField(
                            placeholder: String(localized: "Chercher dans ta galerie", bundle: .app),
                            text: $filter
                        )
                        .padding(.horizontal, 18)
                        .padding(.bottom, 10)
                    }
                    status
                    list
                }
            }
            .padding(.bottom, 12)
            .wideColumn()
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private var status: some View {
        if reading == .failed {
            VStack(alignment: .leading, spacing: 0) {
                Text("On n'a pas pu lire sa galerie. Si le film y est déjà, on ne lui enverra rien.", bundle: .app)
                    .planFont(13)
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Button { Task { await readFriend() } } label: {
                    Text("Réessayer", bundle: .app)
                        .planFont(13, weight: .medium)
                        .foregroundStyle(Ink.ink)
                        .frame(minHeight: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle())
            }
            .padding(.horizontal, Metrics.margin)
        } else if seenCount > 0 {
            Text("\(profile.displayName) a déjà vu \(seenCount) de tes \(films.count) films.", bundle: .app)
                .planFont(13.5)
                .monospacedDigit()
                .foregroundStyle(Ink.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Metrics.margin)
                .padding(.bottom, 4)
        }
    }

    /// Ce qu'on peut envoyer d'abord, puis ce qu'on ne peut pas.
    @ViewBuilder
    private var list: some View {
        let shown = filtered
        let seen = shown.filter { friend.seen.contains($0.id) }
        let suggested = shown.filter { !friend.seen.contains($0.id) && friend.suggested.contains($0.id) }
        let available = shown.filter { !friend.seen.contains($0.id) && !friend.suggested.contains($0.id) }

        if shown.isEmpty {
            Text("Aucun film de ta galerie ne correspond.", bundle: .app)
                .planFont(13)
                .foregroundStyle(Ink.ink2)
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 12)
        }
        if !available.isEmpty {
            if !seen.isEmpty || !suggested.isEmpty {
                sectionTitle(String(localized: "Tu peux lui recommander", bundle: .app))
            }
            ForEach(available) { row($0) }
        }
        if !seen.isEmpty {
            sectionTitle(seen.count == 1
                ? String(localized: "\(profile.displayName) l'a déjà vu", bundle: .app)
                : String(localized: "\(profile.displayName) les a déjà vus", bundle: .app))
            ForEach(seen) { blockedRow($0, isSeen: true) }
        }
        if !suggested.isEmpty {
            sectionTitle(suggested.count == 1
                ? String(localized: "Déjà recommandé", bundle: .app)
                : String(localized: "Déjà recommandés", bundle: .app))
            ForEach(suggested) { blockedRow($0, isSeen: false) }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(verbatim: text)
            .planTitle(19)
            .foregroundStyle(Ink.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 20)
            .padding(.bottom, 8)
    }

    /// Un film qu'on ne peut pas envoyer. Le toucher dit pourquoi.
    private func blockedRow(_ entry: GalleryEntry, isSeen: Bool) -> some View {
        let state = isSeen
            ? String(localized: "Déjà vu", bundle: .app)
            : String(localized: "Déjà recommandé", bundle: .app)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button {
            notice = (
                isSeen
                    ? String(localized: "\(profile.displayName) a déjà vu « \(entry.title) »", bundle: .app)
                    : String(localized: "Tu lui as déjà recommandé « \(entry.title) »", bundle: .app),
                String(localized: "Choisis un autre film.", bundle: .app)
            )
        } label: {
            layout {
                HStack(spacing: 12) {
                    PosterTile(posterPath: entry.posterPath, title: entry.title, width: 40, cornerRadius: Metrics.radius)
                        .grayscale(1)
                        .overlay(Ink.ground.opacity(0.5))
                        .overlay {
                            if isSeen {
                                Image(systemName: "checkmark")
                                    .planFont(15, weight: .semibold)
                                    .foregroundStyle(Ink.paper)
                            }
                        }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: entry.title)
                            .planFont(14.5, weight: .medium)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                        if let year = year(entry) {
                            Text(verbatim: year).planFont(12.5).monospacedDigit()
                        }
                    }
                    .foregroundStyle(Ink.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HallTag(state)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(entry.title), \(state)"))
        .accessibilityAddTraits(.isButton)
    }

    private func year(_ entry: GalleryEntry) -> String? {
        entry.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
    }

    /// Pour qui : l'avatar et le nom, comme sur le profil qu'on vient de
    /// quitter, pour qu'on ne se demande pas à qui part le film.
    private var header: some View {
        HStack(spacing: 12) {
            HallAvatar(seed: profile.id, initial: profile.initials, url: profile.avatarURL, size: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "Pour \(profile.displayName)", bundle: .app))
                    .planTitle(17)
                    .foregroundStyle(Ink.ink)
                    .lineLimit(2)
                Text("Choisis un film de ta galerie.", bundle: .app)
                    .planFont(12.5)
                    .foregroundStyle(Ink.ink2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 16)
        .padding(.bottom, 18)
    }

    private func row(_ entry: GalleryEntry) -> some View {
        let isOn = selectedID == entry.id
        return Button {
            Haptics.impact(.light)
            selectedID = isOn ? nil : entry.id
        } label: {
            HStack(spacing: 12) {
                PosterTile(posterPath: entry.posterPath, title: entry.title, width: 40, cornerRadius: Metrics.radius)

                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title)
                        .planFont(14.5, weight: .medium)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        if let year = year(entry) {
                            Text(verbatim: year)
                                .monospacedDigit()
                        }
                        if entry.isLoved {
                            DetailHeartShape()
                                .fill(Color(hex: 0xC25562))
                                .frame(width: 10, height: 9)
                                .accessibilityHidden(true)
                        }
                    }
                    .planFont(12.5)
                    .foregroundStyle(Ink.ink2)
                }

                Spacer(minLength: 6)

                // La case retenue s'allume, comme dans la feuille qui part du
                // film : ce qui est choisi est acquis.
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(isOn ? Color.clear : Ink.ruleSet, lineWidth: 1)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            .fill(isOn ? Ink.light : Color.clear)
                    )
                    .frame(width: 20, height: 20)
                    .animation(Metrics.shift, value: isOn)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(entry.isLoved ? String(localized: "Coup de cœur", bundle: .app) : "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Envoi

    /// Le libellé dit exactement ce qui va partir, et à qui.
    private var sendBar: some View {
        TopFilmsFooter(notice: notice, onNoticeEnd: { notice = nil }) {
            PlanButton(
                title: selected.map { String(localized: "Recommander « \($0.title) »", bundle: .app) }
                    ?? String(localized: "Choisis un film", bundle: .app),
                loadingTitle: String(localized: "Envoi…", bundle: .app),
                isLoading: isSending,
                isEnabled: selected != nil,
                height: Metrics.control
            ) {
                Haptics.impact(.medium)
                Task { await send() }
            }
        }
    }

    private func send() async {
        guard let entry = selected, !isSending else { return }
        isSending = true
        defer { isSending = false }

        let name = profile.displayName
        var outcome = SuggestionOutcome(film: entry.title, sent: [], alreadySeen: [], hadFailure: false)
        do {
            try await socialStore.sendSuggestion(to: profile.id, item: entry.mediaItem)
            outcome = SuggestionOutcome(film: entry.title, sent: [name], alreadySeen: [], hadFailure: false)
            Haptics.success()
            // Premier envoi : le bon moment pour proposer les notifications,
            // une fois cette feuille refermée.
            NotificationPermission.shared.offer(.firstSuggestion)
        } catch SocialError.targetAlreadySeen {
            outcome = SuggestionOutcome(film: entry.title, sent: [], alreadySeen: [name], hadFailure: false)
        } catch SocialError.alreadySuggested {
            // Déjà recommandé : le film est déjà chez la personne, ce n'est
            // pas un échec, c'est comme s'il était parti.
            outcome = SuggestionOutcome(film: entry.title, sent: [name], alreadySeen: [], hadFailure: false)
        } catch SocialError.dailyLimit {
            outcome = SuggestionOutcome(film: entry.title, sent: [], alreadySeen: [], hadFailure: false, hitDailyLimit: true)
        } catch is CancellationError {
            return
        } catch {
            outcome = SuggestionOutcome(film: entry.title, sent: [], alreadySeen: [], hadFailure: true)
        }
        onSent(outcome)
        dismiss()
    }
}
