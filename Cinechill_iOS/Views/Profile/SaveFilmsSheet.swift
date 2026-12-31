//
//  SaveFilmsSheet.swift
//  Cinechill_iOS
//

import SwiftUI
import FirebaseAuth

/// « Sauvegarder mes films » : rattacher le compte du téléphone à Apple ou
/// Google, pour retrouver sa galerie sur un autre appareil.
///
/// La même feuille porte la suite, quand ce compte Apple ou Google a déjà une
/// galerie : elle demande avant de réunir les deux (voir
/// `AuthService.saveFilms`). La feuille ne se ferme alors pas d'un geste : il
/// faut choisir.
///
/// S'ouvre depuis les réglages, et une seule fois d'elle-même, à 50 films
/// (`SaveFilmsPrompt`).
struct SaveFilmsSheet: View {
    @EnvironmentObject private var authService: AuthService
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case choose
        case merge(AccountMerge)
    }

    @State private var phase: Phase = .choose
    @State private var working: AuthService.SaveProvider?
    @State private var isMerging = false
    @State private var failure: AuthFailure?
    @State private var contentHeight: CGFloat = 320
    @State private var bottomInset: CGFloat = 0

    private var isBusy: Bool { working != nil || isMerging }

    private var pendingMerge: AccountMerge? {
        if case .merge(let merge) = phase { return merge }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch phase {
                case .choose:
                    choose
                case .merge(let merge):
                    mergeQuestion(merge)
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, 28)
            .padding(.bottom, 10)
            .animation(Metrics.shift, value: failure)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                contentHeight = height
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.bottom
        } action: { inset in
            bottomInset = inset
        }
        .background(Ink.ground2.ignoresSafeArea())
        .presentationDetents([.height(contentHeight + bottomInset), .large])
        .presentationDragIndicator(pendingMerge == nil ? .visible : .hidden)
        .presentationBackground(Ink.ground2)
        // Une question en suspens entre deux comptes ne se balaie pas : il
        // faut dire « Réunir » ou « Annuler ».
        .interactiveDismissDisabled(pendingMerge != nil || isBusy)
    }

    // MARK: - Le choix

    @ViewBuilder
    private var choose: some View {
        heading(
            String(localized: "Sauvegarder mes films", bundle: .app),
            String(localized: "Connecte-toi avec Apple ou Google. Tu retrouveras ta galerie et ta watchlist sur un autre appareil.", bundle: .app)
        )

        alert

        VStack(spacing: 10) {
            PlanSecondaryButton(
                title: String(localized: "Continuer avec Apple", bundle: .app),
                icon: Image(systemName: "apple.logo"),
                isEnabled: !isBusy
            ) {
                save(with: .apple)
            }
            // Le « G » officiel, tiré du SDK Google Sign-In : la charte de
            // Google le demande.
            PlanSecondaryButton(
                title: String(localized: "Continuer avec Google", bundle: .app),
                icon: Image("google"),
                isEnabled: !isBusy
            ) {
                save(with: .google)
            }
            // L'app Android n'a pas la connexion Apple.
            Text("Pour retrouver tes films sur Android, choisis Google.", bundle: .app)
                .planFont(12.5)
                .foregroundStyle(Ink.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
            quiet(String(localized: "Plus tard", bundle: .app)) { dismiss() }
        }
        .padding(.top, 24)
    }

    // MARK: - La réunion

    @ViewBuilder
    private func mergeQuestion(_ merge: AccountMerge) -> some View {
        heading(
            String(localized: "Tu as déjà un compte Cinechill", bundle: .app),
            String(localized: "Sa galerie contient \(merge.existingFilms) films.", bundle: .app)
                + " "
                + String(localized: "On peut y ajouter les \(merge.phoneFilms) films de cet appareil.", bundle: .app)
        )

        alert

        VStack(spacing: 10) {
            PlanButton(
                title: String(localized: "Réunir mes films", bundle: .app),
                isLoading: isMerging,
                isEnabled: !isMerging
            ) {
                complete(merge)
            }
            quiet(String(localized: "Annuler", bundle: .app)) {
                cancel(merge)
            }
        }
        .padding(.top, 24)
    }

    // MARK: - Les pièces

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .planTitle(24)
                .foregroundStyle(Ink.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .planFont(14.5)
                .foregroundStyle(Ink.ink2)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
    }

    @ViewBuilder
    private var alert: some View {
        if let failure {
            PlanAlert(message: failure.message, retry: nil)
                .padding(.top, 20)
                .transition(.opacity)
        }
    }

    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .planFont(14, weight: .medium)
                .foregroundStyle(Ink.ink2)
                .frame(maxWidth: .infinity)
                .frame(minHeight: Metrics.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
        .disabled(isBusy)
    }

    // MARK: - Les gestes

    private func save(with provider: AuthService.SaveProvider) {
        guard !isBusy else { return }
        working = provider
        failure = nil
        Task {
            defer { working = nil }
            do {
                switch try await authService.saveFilms(with: provider) {
                case .saved:
                    Haptics.success()
                    dismiss()
                case .cancelled:
                    break
                case .merge(let merge):
                    withAnimation(Metrics.shift) { phase = .merge(merge) }
                }
            } catch let error as AuthFailure {
                report(error)
            } catch {
                report(AuthFailure(field: .form, message: error.localizedDescription))
            }
        }
    }

    private func complete(_ merge: AccountMerge) {
        guard !isMerging else { return }
        isMerging = true
        failure = nil
        Task {
            defer { isMerging = false }
            do {
                try await authService.completeMerge(merge)
                Haptics.success()
                dismiss()
            } catch let error as AuthFailure {
                report(error)
            } catch {
                report(AuthFailure(field: .form, message: error.localizedDescription))
            }
        }
    }

    private func cancel(_ merge: AccountMerge) {
        guard !isMerging else { return }
        isMerging = true
        failure = nil
        Task {
            defer { isMerging = false }
            do {
                try await authService.cancelMerge(merge)
                dismiss()
            } catch let error as AuthFailure {
                report(error)
            } catch {
                report(AuthFailure(field: .form, message: error.localizedDescription))
            }
        }
    }

    private func report(_ error: AuthFailure) {
        Haptics.warning()
        AccessibilityNotification.Announcement(error.message).post()
        failure = error
    }
}

/// La feuille offerte d'elle-même, une seule fois par compte, quand la galerie
/// atteint 50 films : c'est le moment où il y a vraiment quelque chose à
/// perdre, et celui où CinéMatch s'ouvre. Ensuite, elle reste dans les
/// réglages.
///
/// L'app ne peut pas savoir si le trousseau iCloud de la personne est actif,
/// donc si ses films la suivraient déjà sur un nouvel iPhone : la feuille se
/// propose à tous les comptes sans compte, une fois.
enum SaveFilmsPrompt {
    static let threshold = 50

    private static func key(_ uid: String) -> String { "saveFilms.offered.\(uid)" }

    @MainActor
    static func isDue(filmCount: Int, isAnonymous: Bool) -> Bool {
        guard isAnonymous, filmCount >= threshold, let uid = Auth.auth().currentUser?.uid else { return false }
        return !UserDefaults.standard.bool(forKey: key(uid))
    }

    @MainActor
    static func markOffered() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        UserDefaults.standard.set(true, forKey: key(uid))
    }
}
