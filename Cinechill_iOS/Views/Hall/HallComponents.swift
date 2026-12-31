//
//  HallComponents.swift
//  Cinechill_iOS
//

import SwiftUI

/// Les destinations du Hall, atteintes depuis le profil.
///
/// Le social n'ajoute aucun onglet : la barre tient cinq positions
/// calculées, et une sixième casserait autant le rythme de la barre que la
/// taille des cibles. Ces trois routes se greffent donc sur le profil, qui
/// existait déjà.
enum HallRoute: Hashable {
    case following
    case followers
    case search
}

/// L'avatar d'un utilisateur, à n'importe quelle taille.
///
/// Le repli n'est jamais une silhouette générique : c'est l'initiale sur un
/// aplat dérivé de l'identifiant. Deux profils sans photo restent ainsi
/// distinguables dans une liste, ce qu'une même icône grise rendrait
/// impossible.
struct HallAvatar: View {
    let seed: String
    let initial: String
    var url: URL?
    var size: CGFloat = 34

    var body: some View {
        // L'initiale reste dessous : l'adresse gardée d'une photo changée
        // depuis ne répond plus, et laissait un rond vide.
        ZStack {
            fallback
            if url != nil { PosterImageView(url: url, showsPlaceholder: false) }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        ZStack {
            // Un aplat, pas un dégradé : la direction n'en admet aucun de
            // décoratif. La teinte suffit à distinguer deux profils.
            Self.palette(for: seed)[0]
            Text(initial)
                .font(.system(size: size * 0.40, weight: .semibold)) // l'initiale suit l'avatar, pas le texte
                .foregroundStyle(Ink.ground)
        }
    }

    /// Cinq duos repris de la palette de l'app — étain, or, améthyste, jade,
    /// acier. Le choix est déterministe : le même profil garde sa couleur
    /// d'un écran à l'autre.
    private static func palette(for seed: String) -> [Color] {
        let sets: [[Color]] = [
            [Color(hex: 0x9EEBFF), Color(hex: 0x5FA8D3)],
            [Color(hex: 0xE0B24A), Color(hex: 0xA97C52)],
            [Color(hex: 0xA98CE8), Color(hex: 0x6F5BC4)],
            [Color(hex: 0x5EE0C0), Color(hex: 0x2F9E86)],
            [Color(hex: 0xB8C2D0), Color(hex: 0x75808E)],
        ]
        let hash = seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        return sets[hash % sets.count]
    }
}

/// Plusieurs avatars superposés — utilisé quand un film a été recommandé par
/// plus d'une personne. Trois au maximum : au-delà, c'est le libellé qui
/// porte le compte.
struct HallAvatarStack: View {
    let recommenders: [Recommender]
    var size: CGFloat = 26

    private var shown: [Recommender] { Array(recommenders.prefix(3)) }

    var body: some View {
        HStack(spacing: -size * 0.34) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, person in
                HallAvatar(
                    seed: person.uid,
                    initial: person.initial,
                    url: person.avatarURL,
                    size: size
                )
                .overlay(Circle().strokeBorder(Ink.ground, lineWidth: 1.5))
                .zIndex(Double(shown.count - index))
            }
        }
    }
}

/// Le bouton de suivi, dans ses deux états.
///
/// « Suivi » se vide de sa couleur : l'action accomplie n'a pas à continuer
/// d'attirer l'œil. Aucune confirmation au désabonnement — c'est réversible
/// d'un tap, une alerte y ajouterait une cérémonie injustifiée.
struct HallFollowButton: View {
    let isFollowing: Bool
    var isBusy: Bool = false
    var fullWidth: Bool = false
    /// Toute la largeur, à la hauteur compacte : la carte d'un profil à suivre
    /// n'a pas la place du bouton de 42 pt du profil public.
    var stretches: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isBusy {
                    CinechillSpinner(size: 13, tint: isFollowing ? .brand : .onPaper)
                } else {
                    Text(isFollowing ? String(localized: "Suivi", bundle: .app) : String(localized: "Suivre", bundle: .app))
                        .planFont(12.5, weight: isFollowing ? .regular : .semibold)
                }
            }
            .foregroundStyle(isFollowing ? Ink.ink2 : Ink.ground)
            .frame(maxWidth: fullWidth || stretches ? .infinity : nil)
            .padding(.horizontal, fullWidth || stretches ? 0 : 14)
            .padding(.vertical, fullWidth ? 13 : 7)
            .background {
                if isFollowing {
                    RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                        .strokeBorder(Ink.ruleSet, lineWidth: 1)
                } else {
                    // Suivre est l'action de l'écran, pas un état : elle prend le
                    // papier, comme tout aplat d'action principale.
                    RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                        .fill(Ink.paper)
                }
            }
            // La version compacte ne dessine que 29 pt de haut : la cible
            // gagne 8 pt de part et d'autre sans déplacer la mise en page,
            // comme `PlanChip`.
            .padding(.vertical, fullWidth ? 0 : 8)
            .contentShape(Rectangle())
            .padding(.vertical, fullWidth ? 0 : -8)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.94))
        .disabled(isBusy)
        .accessibilityLabel(isFollowing ? String(localized: "Se désabonner", bundle: .app) : String(localized: "Suivre", bundle: .app))
    }
}

/// Une ligne de profil : avatar, nom, pseudo, et l'action de suivi.
/// Le nombre de films vus départage deux homonymes mieux qu'un identifiant.
struct HallProfileRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Les tailles d'accessibilité empilent ce qui, à côté, écraserait le texte.
    private var isLargeType: Bool { typeSize.isAccessibilitySize }
    let profile: PublicProfile
    var showsGalleryCount: Bool = true
    /// Une ligne de plus sous le pseudo : la raison d'un profil à suivre.
    var note: String?
    var isFollowing: Bool
    var isBusy: Bool = false
    let onToggleFollow: () -> Void

    var body: some View {
        HStack(alignment: isLargeType ? .top : .center, spacing: 10) {
            HallAvatar(
                seed: profile.id,
                initial: profile.initials,
                url: profile.avatarURL,
                size: 38
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.displayName)
                    .planFont(14, weight: .medium)
                    .foregroundStyle(Ink.ink)
                    .lineLimit(isLargeType ? 3 : 1)
                Text(subtitle)
                    .planFont(11.5)
                    .foregroundStyle(Ink.ink2)
                    .lineLimit(isLargeType ? 2 : 1)
                if let note, note != seen {
                    Text(note)
                        .planFont(11.5)
                        .foregroundStyle(Ink.ink)
                        .lineLimit(2)
                }

                // Aux tailles d'accessibilité, « Suivre » passe sous le nom :
                // à côté, il ne laissait au nom que quelques lettres.
                if isLargeType {
                    HallFollowButton(isFollowing: isFollowing, isBusy: isBusy, action: onToggleFollow)
                        .padding(.top, 6)
                }
            }

            Spacer(minLength: 6)

            if !isLargeType {
                HallFollowButton(isFollowing: isFollowing, isBusy: isBusy, action: onToggleFollow)
            }
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }

    /// « 214 vus · @lea ». Le compte passe devant : un pseudo long se
    /// coupe à la fin de la ligne, et c'est lui qui peut y perdre.
    private var subtitle: String {
        // Un profil sans nom porte déjà son pseudo en titre.
        let handle = profile.displayName == profile.handle ? nil : profile.handleDisplay
        guard showsGalleryCount else { return handle ?? profile.handleDisplay }
        return [seen, handle].compactMap { $0 }.joined(separator: " · ")
    }

    private var seen: String {
        profile.galleryCount > 0
            ? FollowSuggestion.seenCount(profile.galleryCount)
            : String(localized: "Rien vu pour l'instant", bundle: .app)
    }
}

/// L'état vide du Hall.
///
/// Il ne dessine plus rien : les six états vides de l'application — galerie,
/// watchlist, deck (deux cas), hall, genre — avaient chacun leur mise en page et
/// tous s'appuyaient sur `.borderedProminent` teinté d'indigo. `PlanEmptyState`
/// est désormais le seul, et ce nom reste comme point d'entrée du Hall pour ne
/// pas réécrire ses appels.
struct HallEmptyState: View {
    let icon: CinechillHallIcon
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        PlanEmptyState(
            icon: icon,
            title: title,
            message: message,
            actionTitle: actionTitle,
            action: action
        )
        .padding(.horizontal, Metrics.margin)
    }
}

/// Le bandeau de confirmation d'un envoi.
///
/// Trois secondes, pas un écran de succès : on revient d'où l'on venait. Il
/// nomme les personnes et le film — « Recommandé à Léa et Sofiane », jamais
/// « Envoyé ! ». Quand un destinataire avait vu le film entretemps, il le dit
/// aussi précisément, sans faire disparaître les envois réussis.
struct SuggestionOutcomeBanner: View {
    let outcome: SuggestionOutcome

    private var isPartial: Bool {
        !outcome.alreadySeen.isEmpty || !outcome.failed.isEmpty || outcome.hitDailyLimit
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Le point de lumière quand tout est parti, l'écart quand une partie
            // n'a pas pu l'être. Deux signes déjà connus, pas deux pictogrammes.
            Group {
                if isPartial {
                    PlanLight(tint: Ink.warn)
                } else {
                    PlanLight()
                }
            }
            .padding(.top, 6)

            VStack(alignment: .leading, spacing: 3) {
                Text(outcome.title)
                    .planFont(13.5, weight: .medium)
                    .foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let message = outcome.message {
                    Text(message)
                        .planFont(11.5)
                        .foregroundStyle(Ink.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Ink.ground)
        .overlay(alignment: .top) { PlanEdge(tint: isPartial ? Ink.warn : Ink.ruleSet) }
        .overlay(alignment: .bottom) { PlanEdge() }
        .padding(.bottom, 18)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        // Trois secondes à l'écran, puis plus rien : VoiceOver doit l'entendre
        // au moment où il paraît.
        .accessibilityElement(children: .combine)
        .onAppear {
            let spoken = [outcome.title, outcome.message].compactMap { $0 }.joined(separator: " ")
            AccessibilityNotification.Announcement(spoken).post()
        }
    }
}

/// Le champ de recherche du Hall — la loupe est la lentille-salle, pas le
/// symbole système.
struct HallSearchField: View {
    let placeholder: String
    @Binding var text: String
    var isBusy: Bool = false
    /// Prend la main dès l'ouverture, clavier compris : on n'ouvre la
    /// recherche que pour taper. Une fois seulement, pas au retour d'une fiche.
    var focusesOnAppear: Bool = false

    @FocusState private var isFocused: Bool
    @State private var hasFocusedOnce = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CinechillHallIconView(.chercher)
                    .frame(width: 16, height: 16)
                    .foregroundStyle(isFocused ? Ink.ink : Ink.ink2)

                TextField("", text: $text, prompt: Text(placeholder).foregroundColor(Ink.ink3))
                    .planFont(15)
                    .foregroundStyle(Ink.ink)
                    .tint(Ink.ink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isFocused)

                if isBusy {
                    CinechillSpinner(size: 14)
                } else if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        // La croix de la famille, pas le bouton plein du système.
                        PlanClearGlyph()
                            .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                            .foregroundStyle(Ink.ink3)
                            .frame(width: 14, height: 14)
                            .contentShape(Rectangle().inset(by: -15))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "Effacer la recherche", bundle: .app))
                }
            }
            .frame(minHeight: Metrics.field)
            // Même raison que dans `PlanField` : 32 pt ne font que 5,0 mm, et la
            // croix d'effacement garde sa propre cible puisqu'un bouton enfant
            // consomme ses taps avant le geste posé sur la rangée.
            .contentShape(Rectangle().inset(by: -8))
            .onTapGesture { isFocused = true }

            // L'état ne s'exprime que par la valeur du filet — comme dans
            // `PlanField`. Pas de fond qui s'allume, pas de bordure qui apparaît.
            Rectangle()
                .fill(isFocused ? Ink.ink : (text.isEmpty ? Ink.rule : Ink.ruleSet))
                .frame(height: 1)
        }
        .animation(Metrics.shift, value: isFocused)
        .task {
            guard focusesOnAppear, !hasFocusedOnce else { return }
            hasFocusedOnce = true
            // Après la poussée : demandé pendant la transition, le clavier
            // monte en même temps que l'écran glisse, et l'un saccade l'autre.
            try? await Task.sleep(for: .milliseconds(350))
            isFocused = true
        }
    }
}

/// La croix d'effacement, dans l'écriture de la famille.
struct PlanClearGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}
