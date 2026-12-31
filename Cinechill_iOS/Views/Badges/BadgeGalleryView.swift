//
//  BadgeGalleryView.swift
//  Cinechill_iOS
//

import SwiftUI

/// La galerie de badges — la collection, obtenus et verrouillés côte à côte.
///
/// Les verrouillés gardent leur silhouette et leur composition exactes,
/// éteintes en pierre : on voit précisément ce qu'on n'a pas, c'est le moteur.
struct BadgeGalleryView: View {
    @Bindable var model: BadgesViewModel
    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var selected: Badge?

    private let columns = [GridItem(.adaptive(minimum: 92, maximum: 130), spacing: 14)]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    if model.errorMessage != nil, !model.hasProgress {
                        // Sans réponse du serveur, la grille montrait quinze
                        // badges verrouillés, à zéro : un faux état, sans un mot.
                        PlanEmptyState(
                            icon: .hall,
                            title: String(localized: "On n'a pas pu charger tes badges", bundle: .app),
                            message: String(localized: "Vérifie ta connexion, puis réessaie.", bundle: .app),
                            actionTitle: String(localized: "Réessayer", bundle: .app),
                            action: { Task { await model.refreshIfNeeded(libraryStore.badgeFacts) } }
                        )
                        .padding(.top, 56)
                        .padding(.horizontal, Metrics.margin)
                    } else if model.filteredBadges.isEmpty {
                        // Un filtre sans résultat disait le vide sans un mot.
                        PlanEmptyState(
                            icon: .hall,
                            title: model.filter == .locked
                                ? String(localized: "Tout est débloqué", bundle: .app)
                                : String(localized: "Aucun badge pour l'instant", bundle: .app),
                            message: model.filter == .locked
                                ? String(localized: "Il ne te reste aucun badge à obtenir.", bundle: .app)
                                : String(localized: "Ton premier film ajouté t'en donne un.", bundle: .app)
                        )
                        .padding(.top, 56)
                        .padding(.horizontal, Metrics.margin)
                    } else {
                        LazyVGrid(columns: columns, spacing: 24) {
                            ForEach(model.filteredBadges) { badge in
                                cell(badge)
                            }
                        }
                        .padding(.horizontal, Metrics.margin)
                        .padding(.top, 18)
                        .padding(.bottom, 28)
                    }
                } header: {
                    filterBar
                }
            }
            .wideColumn(Wide.page)
        }
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) {
            PlanHeader(String(localized: "Mes badges", bundle: .app)) {
                PlanHeaderCount(value: "\(model.unlockedCount.formatted(.number.locale(AppLanguage.current.locale))) / \(model.totalCount.formatted(.number.locale(AppLanguage.current.locale)))")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await model.refreshIfNeeded(libraryStore.badgeFacts) }
        .sheet(item: $selected) { badge in
            BadgeDetailView(
                badge: badge,
                progress: model.progress(for: badge),
                // Une fois le badge affiché, on referme la galerie pour révéler
                // le profil directement — pas juste la fiche.
                onDisplayedOnProfile: {
                    selected = nil
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        dismiss()
                    }
                }
            )
            .presentationDetents([.medium, .large])
        }
    }

    /// Le voile de la nuit remplace `ultraThinMaterial` : la même lisibilité
    /// sous l'en-tête épinglé, sans emprunter l'esthétique du système.
    private var filterBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                ForEach(BadgesViewModel.Filter.allCases) { option in
                    PlanChip(title: option.label, isOn: model.filter == option) {
                        model.filter = option
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 12)

            PlanEdge()
        }
        .background(PlanGround())
    }

    private func cell(_ badge: Badge) -> some View {
        let state = model.progress(for: badge)
        return Button {
            selected = badge
        } label: {
            VStack(spacing: 9) {
                BadgeView(badge: badge, isUnlocked: state.unlocked, size: 88)

                Text(badge.displayName(unlocked: state.unlocked))
                    .planFont(10.5, weight: .medium)
                    .foregroundStyle(state.unlocked ? Ink.ink : Ink.ink2)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                // Avant la réponse du serveur, chaque badge valait « 0 / 1 » :
                // on ne montre un compte qu'une fois qu'il est vrai.
                if !state.unlocked, badge.isSecret || model.hasProgress {
                    Text(badge.isSecret
                         ? String(localized: "Secret", bundle: .app)
                         : "\(state.current.formatted(.number.locale(AppLanguage.current.locale))) / \(state.target.formatted(.number.locale(AppLanguage.current.locale)))")
                        .planLabel()
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink2)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressableScaleStyle(scale: 0.94))
    }
}

/// La fiche d'un badge : ce qu'il représente, et ce qui manque exactement.
///
/// **Le badge est la seule couleur de l'écran.** C'est la règle que la carte de
/// signature du profil applique déjà, écrite dans son propre commentaire — si la
/// page a son identité chromatique et le badge la sienne, les deux se battent.
/// Sa fiche faisait exactement l'inverse : jauge et bouton en dégradé
/// indigo→rose, confirmation verte posée sur l'objet lui-même.
///
/// La couleur de rareté, elle, est conservée : c'est un système illustratif
/// adossé aux artworks, pas une sémantique iOS empruntée. On ne force pas
/// l'identité là où une couleur porte une information que rien d'autre ne porte.
struct BadgeDetailView: View {
    let badge: Badge
    let progress: BadgeProgress
    /// Appelé après l'animation de confirmation, uniquement quand le badge vient
    /// d'être choisi (pas quand on le retire) — c'est ce qui referme la galerie
    /// pour révéler le profil avec le nouveau badge.
    var onDisplayedOnProfile: (() -> Void)?

    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false

    private var isDisplayed: Bool { libraryStore.displayedBadgeID == badge.id }

    var body: some View {
        ZStack {
            PlanGround().ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        BadgeView(badge: badge, isUnlocked: progress.unlocked, size: 138)
                            .padding(.top, 34)

                        Text(badge.displayName(unlocked: progress.unlocked))
                            .planTitle(26)
                            .foregroundStyle(Ink.ink)
                            .multilineTextAlignment(.center)
                            .padding(.top, 26)

                        Text(badge.rarity.label)
                            .planLabel()
                            .foregroundStyle(badge.rarity.accent)
                            .padding(.top, 9)

                        Text(badge.displayCondition(unlocked: progress.unlocked))
                            .planFont(13.5)
                            .foregroundStyle(Ink.ink2)
                            .multilineTextAlignment(.center)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 16)

                        if progress.unlocked {
                            unlockedNote
                        } else if !badge.isSecret {
                            progressBlock
                        } else if let detail = progress.detail {
                            Text(detail)
                                .planFont(12.5)
                                .foregroundStyle(Ink.ink2)
                                .multilineTextAlignment(.center)
                                .padding(.top, 14)
                        }
                    }
                    .padding(.horizontal, Metrics.margin)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)

                if progress.unlocked {
                    footer
                }
            }
        }
    }

    /// La progression dit ce qui **reste**, pas seulement où l'on en est : c'est
    /// le chiffre manquant qui met en mouvement, et il n'était affiché nulle part.
    /// Le chiffre qui domine est **ce qui reste**, pas ce qui est acquis.
    ///
    /// L'ordre n'est pas cosmétique. Kivetz, Urminsky & Zheng (2006) montrent
    /// sur le terrain que l'effort est fonction de la proportion de distance
    /// *initiale restante*, et non du chemin parcouru : 20 % d'accélération vers
    /// le but, 16 % de temps gagné sur la complétion. Le cumul reste affiché
    /// parce qu'il est l'objet de l'attachement, mais en second.
    ///
    /// Et la ligne de crédit existe pour une autre raison mesurée : Nunes &
    /// Drèze (2006) obtiennent **34 % de complétion contre 19 %** en présentant
    /// un objectif comme déjà entamé, à travail identique. Ici le crédit n'est
    /// pas fabriqué, il dit ce que la galerie contient déjà.
    private var progressBlock: some View {
        let missing = max(0, progress.target - progress.current)

        return VStack(alignment: .leading, spacing: 12) {
            // Un but unique (« finir une saga ») n'a rien à compter : la phrase
            // du dessous dit où l'on en est.
            if progress.target > 1 {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "\(missing > 0 ? missing : progress.current)")
                        .planTitle(26)
                        .monospacedDigit()
                        .foregroundStyle(Ink.ink)

                    // Des films, des jours, des cartes ou des décennies, selon
                    // le badge : la condition, au-dessus, les nomme.
                    Text(missing > 0
                         ? String(localized: "de plus pour l'obtenir", bundle: .app)
                         : String(localized: "sur \(progress.target) · complet", bundle: .app))
                        .planLabel()
                        .foregroundStyle(Ink.ink2)

                    Spacer(minLength: 0)
                }

                PlanProgressRule(fraction: progress.fraction)
            }

            if let detail = progress.detail {
                Text(verbatim: detail)
                    .planFont(13)
                    .foregroundStyle(Ink.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            } else if missing > 0, progress.current > 0 {
                Text(String(localized: "Tu en as déjà \(progress.current) sur \(progress.target).", bundle: .app))
                    .planFont(12)
                    .foregroundStyle(Ink.ink2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 34)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            [
                progress.target > 1 ? String(localized: "\(progress.current) sur \(progress.target)", bundle: .app) : nil,
                progress.detail,
            ].compactMap(\.self).joined(separator: ". ")
        )
    }

    @ViewBuilder
    private var unlockedNote: some View {
        if let date = progress.unlockedAt {
            // La date suit la langue de l'app, pas celle de l'iPhone.
            let day = date.formatted(.dateTime.day().month(.abbreviated).year().locale(AppLanguage.current.locale))
            Text(String(localized: "Obtenu le \(day)", bundle: .app))
                .planLabel()
                .foregroundStyle(Ink.ink2)
                .padding(.top, 26)
        }
    }

    /// Le bouton descend au plancher : position constante, comme partout
    /// ailleurs — le pouce n'apprend qu'une seule hauteur.
    private var footer: some View {
        VStack(spacing: 0) {
            PlanEdge()

            Group {
                if isDisplayed && !isConfirming {
                    PlanSecondaryButton(title: String(localized: "Retirer de mon profil", bundle: .app), height: Metrics.control) {
                        handleTap()
                    }
                } else {
                    PlanButton(
                        title: isConfirming
                            ? String(localized: "Affiché sur ton profil", bundle: .app)
                            : String(localized: "Afficher sur mon profil", bundle: .app),
                        isEnabled: !isConfirming,
                        height: Metrics.control
                    ) {
                        handleTap()
                    }
                    .overlay(alignment: .trailing) {
                        if isConfirming {
                            PlanLight(tint: Ink.ground)
                                .padding(.trailing, 14)
                                .transition(.opacity)
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
        .animation(Metrics.shift, value: isConfirming)
    }

    private func handleTap() {
        let willDisplay = !isDisplayed
        libraryStore.setDisplayedBadge(willDisplay ? badge.id : nil)

        // Retirer un badge n'a pas besoin de mise en scène : seule la sélection
        // d'un nouveau badge mérite la confirmation et le retour au profil.
        guard willDisplay else {
            Haptics.impact(.light)
            dismiss()
            return
        }

        Haptics.success()
        withAnimation(Metrics.shift) { isConfirming = true }

        Task {
            try? await Task.sleep(for: .milliseconds(750))
            if let onDisplayedOnProfile {
                onDisplayedOnProfile()
            } else {
                dismiss()
            }
        }
    }
}
