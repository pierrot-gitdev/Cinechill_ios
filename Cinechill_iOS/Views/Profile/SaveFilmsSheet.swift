//
//  SaveFilmsSheet.swift
//  Cinechill_iOS
//

import SwiftUI
import FirebaseAuth

/// « Sauvegarder mes films » : rattacher le compte du téléphone à Apple ou
/// Google, pour retrouver sa galerie sur un autre appareil.
///
/// Qui a créé son compte par email y entre aussi d'ici. Avant, « J'ai déjà un
/// compte » n'existait que sur l'accueil : une fois dans l'app, il fallait
/// effacer ses données pour y revenir.
///
/// La même feuille porte la suite, quand ce compte a déjà une galerie : elle
/// demande avant de réunir les deux (voir `AuthService.saveFilms`). La feuille
/// ne se ferme alors pas d'un geste : il faut choisir.
///
/// S'ouvre depuis les réglages, et une seule fois d'elle-même, à 50 films
/// (`SaveFilmsPrompt`).
struct SaveFilmsSheet: View {
    @EnvironmentObject private var authService: AuthService
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case choose
        case email
        case merge(AccountMerge)
    }

    private enum FormField: Hashable { case email, password }

    @State private var phase: Phase = .choose
    @State private var working: AuthService.SaveProvider?
    @State private var isMerging = false
    @State private var isEntering = false
    @State private var isSendingReset = false
    @State private var email = ""
    @State private var password = ""
    /// L'adresse à qui le lien vient de partir.
    @State private var resetSentTo: String?
    @FocusState private var focus: FormField?
    @State private var failure: AuthFailure?
    @State private var contentHeight: CGFloat = 320
    @State private var bottomInset: CGFloat = 0

    private var isBusy: Bool { working != nil || isMerging || isEntering || isSendingReset }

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
                case .email:
                    signIn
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
        .scrollDismissesKeyboard(.interactively)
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
            quiet(String(localized: "J'ai déjà un compte avec un email", bundle: .app), tint: Ink.ink) {
                openSignIn()
            }
            quiet(String(localized: "Plus tard", bundle: .app)) { dismiss() }
        }
        .padding(.top, 24)
    }

    // MARK: - L'ancien compte par email

    @ViewBuilder
    private var signIn: some View {
        heading(
            String(localized: "Me connecter", bundle: .app),
            String(localized: "On retrouve ta galerie, et on te demande avant d'y ajouter les films de cet appareil.", bundle: .app)
        )

        VStack(alignment: .leading, spacing: 24) {
            PlanField(
                label: String(localized: "Email", bundle: .app), text: $email, field: .email, focus: $focus,
                keyboard: .emailAddress,
                contentType: .username,
                error: message(for: .email),
                isDisabled: isBusy,
                onSubmit: { focus = .password }
            )
            PlanField(
                label: String(localized: "Mot de passe", bundle: .app), text: $password, field: .password, focus: $focus,
                placeholder: "••••••••",
                isSecure: true,
                contentType: .password,
                submitLabel: .go,
                accessory: .action(String(localized: "Oublié ?", bundle: .app)) { sendReset() },
                error: message(for: .password),
                note: resetSentTo.map {
                    String(localized: "Si un compte existe pour \($0), tu recevras un email dans la minute. Pense à regarder dans tes spams.", bundle: .app)
                },
                isDisabled: isBusy,
                onSubmit: { if canSignIn { enter() } }
            )
        }
        .padding(.top, 24)

        alert

        VStack(spacing: 10) {
            PlanButton(
                title: String(localized: "Se connecter", bundle: .app),
                loadingTitle: String(localized: "Connexion…", bundle: .app),
                isLoading: isEntering,
                isEnabled: canSignIn && !isSendingReset
            ) {
                enter()
            }
            quiet(String(localized: "Retour", bundle: .app)) {
                focus = nil
                failure = nil
                password = ""
                resetSentTo = nil
                withAnimation(Metrics.shift) { phase = .choose }
            }
        }
        .padding(.top, 24)
    }

    private var canSignIn: Bool {
        AuthService.isPlausibleEmail(AuthService.normalize(email)) && !password.isEmpty
    }

    private func message(for field: AuthField) -> String? {
        failure?.field == field ? failure?.message : nil
    }

    // MARK: - La réunion

    @ViewBuilder
    private func mergeQuestion(_ merge: AccountMerge) -> some View {
        heading(
            String(localized: "Tu as déjà un compte Cinechill", bundle: .app),
            galleries(merge)
        )

        if let profile = merge.phoneProfile {
            Text(lostProfile(profile))
                .planFont(14.5, weight: .medium)
                .foregroundStyle(Ink.ink)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
        }

        alert

        VStack(spacing: 10) {
            PlanButton(
                title: merge.phoneGallery.isEmpty
                    ? String(localized: "Utiliser ce compte", bundle: .app)
                    : String(localized: "Réunir mes films", bundle: .app),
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

    private func galleries(_ merge: AccountMerge) -> String {
        let existing = merge.existingGallery.isEmpty
            ? String(localized: "Sa galerie est vide.", bundle: .app)
            : String(localized: "Sa galerie contient \(contents(merge.existingGallery)).", bundle: .app)
        guard !merge.phoneGallery.isEmpty else { return existing }
        return existing + " "
            + String(localized: "On peut y ajouter celle de cet appareil : \(contents(merge.phoneGallery)).", bundle: .app)
    }

    /// « 84 films et 12 séries », sans ce qui manque.
    private func contents(_ gallery: AccountMerge.Gallery) -> String {
        let films = String(localized: "\(gallery.films) films", bundle: .app)
        let series = String(localized: "\(gallery.series) séries", bundle: .app)
        if gallery.series == 0 { return films }
        if gallery.films == 0 { return series }
        return String(localized: "\(films) et \(series)", bundle: .app)
    }

    /// Le profil public du téléphone ne suit pas dans l'autre compte.
    private func lostProfile(_ profile: AccountMerge.Profile) -> String {
        let handle = "@\(profile.handle)"
        return switch profile.followers {
        case 0: String(localized: "Ton pseudo \(handle) ne sera pas conservé.", bundle: .app)
        case 1: String(localized: "Ton pseudo \(handle) et ton abonné ne seront pas conservés.", bundle: .app)
        default: String(localized: "Ton pseudo \(handle) et tes \(profile.followers) abonnés ne seront pas conservés.", bundle: .app)
        }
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
        if let failure, failure.field == .form {
            VStack(alignment: .leading, spacing: 0) {
                PlanAlert(message: failure.message, retry: nil)
                if failure.existingEmail != nil {
                    Button { openSignIn(with: failure.existingEmail) } label: {
                        Text("Me connecter avec cet email", bundle: .app)
                            .planFont(14, weight: .medium)
                            .underline()
                            .foregroundStyle(Ink.ink)
                            .frame(minHeight: Metrics.control)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableScaleStyle(scale: 0.97))
                    .disabled(isBusy)
                }
            }
            .padding(.top, 20)
            .transition(.opacity)
        }
    }

    private func quiet(_ title: String, tint: Color = Ink.ink2, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .planFont(14, weight: .medium)
                .foregroundStyle(tint)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .frame(minHeight: Metrics.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableScaleStyle(scale: 0.97))
        .disabled(isBusy)
    }

    // MARK: - Les gestes

    private func openSignIn(with address: String? = nil) {
        if let address, !address.isEmpty { email = address }
        failure = nil
        withAnimation(Metrics.shift) { phase = .email }
    }

    private func enter() {
        guard !isBusy, canSignIn else { return }
        focus = nil
        isEntering = true
        failure = nil
        resetSentTo = nil
        Task {
            defer { isEntering = false }
            do {
                switch try await authService.saveFilms(email: email, password: password) {
                case .saved:
                    Haptics.success()
                    dismiss()
                case .cancelled:
                    break
                case .merge(let merge):
                    password = ""
                    withAnimation(Metrics.shift) { phase = .merge(merge) }
                }
            } catch let error as AuthFailure {
                report(error)
            } catch {
                report(AuthFailure(field: .form, message: error.localizedDescription))
            }
        }
    }

    /// « Oublié ? » : le lien part à l'adresse déjà saisie, sans changer
    /// d'écran.
    private func sendReset() {
        guard !isBusy else { return }
        isSendingReset = true
        failure = nil
        resetSentTo = nil
        Task {
            defer { isSendingReset = false }
            do {
                try await authService.sendPasswordReset(email: email)
                focus = nil
                resetSentTo = AuthService.normalize(email)
            } catch let error as AuthFailure {
                report(error)
            } catch {
                report(AuthFailure(field: .form, message: error.localizedDescription))
            }
        }
    }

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
