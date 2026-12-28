//
//  FirstLaunchView.swift
//  Cinechill_iOS
//

import SwiftUI

/// La première ouverture, sans compte.
///
/// L'app ne demande plus de créer un compte : l'accueil vient tout de suite
/// après l'ouverture, et « C'est parti » crée en silence un compte anonyme
/// (`AuthService.startAnonymously`). Les films rangés ensuite vivent sur le
/// serveur comme ceux de n'importe quel compte. Les plateformes, les goûts
/// et les gestes suivent, par-dessus les onglets (`OnboardingFlowView`).
///
/// « J'ai déjà un compte » mène à la connexion, pour qui revient avec un
/// email, Apple ou Google. Un lien « mot de passe oublié » reçu par email y
/// mène aussi, directement.
struct FirstLaunchView: View {
    @EnvironmentObject private var authService: AuthService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var resetCode: String?
    var onResetCodeConsumed: () -> Void = {}

    @State private var showsSignIn = false
    @State private var isStarting = false
    @State private var failure: AuthFailure?

    var body: some View {
        ZStack {
            if showsSignIn {
                AuthView(
                    resetCode: resetCode,
                    onResetCodeConsumed: onResetCodeConsumed,
                    onBack: { showsSignIn = false }
                )
                .transition(.opacity)
            } else {
                welcome
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.22), value: showsSignIn)
        // Le code du lien s'oublie dès qu'il est vérifié : c'est la connexion
        // qui reste, pour choisir le nouveau mot de passe.
        .onChange(of: resetCode, initial: true) { _, code in
            if code != nil { showsSignIn = true }
        }
    }

    private var welcome: some View {
        ZStack {
            PlanGround().ignoresSafeArea()
                // Les affiches embarquées, posées avant le mur.
                .onAppear { OnboardingFilms.seedPosterCache() }
            OnboardingWelcomePage()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }

    // MARK: - Le bas de l'accueil

    /// Le bouton à la place qu'il garde sur toutes les pages du parcours, et
    /// deux lignes dessous : le retour des comptes existants, et ce qu'on
    /// accepte en continuant.
    private var footer: some View {
        VStack(spacing: 0) {
            if let failure {
                PlanAlert(message: failure.message, retry: retryAction)
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }

            PlanButton(
                title: String(localized: "C'est parti", bundle: .app),
                isLoading: isStarting,
                action: start
            )

            Button {
                showsSignIn = true
            } label: {
                Text("J'ai déjà un compte", bundle: .app)
                    .planFont(14.5, weight: .medium)
                    .foregroundStyle(Ink.ink)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableScaleStyle())
            .disabled(isStarting)
            .padding(.top, 4)

            Text(legalNotice)
                .planFont(11)
                .foregroundStyle(Ink.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .wideColumn(560)
        .background(Ink.ground)
        .animation(Metrics.shift, value: failure)
    }

    /// « Tu acceptes les conditions » sans pouvoir les lire n'engage personne,
    /// et l'App Store exige la politique à portée de doigt. Les deux mots sont
    /// des liens soulignés : la couleur seule ne les distinguerait pas.
    private var legalNotice: AttributedString {
        let terms = LegalPage.terms.url.absoluteString
        let privacy = LegalPage.privacy.url.absoluteString
        let source = String(localized: "En continuant, tu acceptes les [conditions d'utilisation](\(terms)) et la [politique de confidentialité](\(privacy)).", bundle: .app)
        var text = (try? AttributedString(markdown: source)) ?? AttributedString(source)
        for run in text.runs where run.link != nil {
            text[run.range].underlineStyle = .single
            text[run.range].foregroundColor = Ink.ink
        }
        return text
    }

    // MARK: - Le départ

    /// Typée ici : un ternaire entre `nil` et une méthode, dans un corps de
    /// vue, fait échouer le compilateur sans diagnostic.
    private var retryAction: (() -> Void)? {
        guard failure?.isRetryable == true else { return nil }
        return { start() }
    }

    /// Crée le compte du téléphone. La suite ne dépend pas de cette vue :
    /// dès que la session existe, `RootView` passe aux onglets et le
    /// parcours reprend aux plateformes.
    private func start() {
        guard !isStarting else { return }
        isStarting = true
        failure = nil
        Task {
            defer { isStarting = false }
            do {
                try await authService.startAnonymously()
            } catch let error as AuthFailure {
                Haptics.warning()
                AccessibilityNotification.Announcement(error.message).post()
                failure = error
            } catch {
                failure = AuthFailure(field: .form, message: error.localizedDescription, isRetryable: true)
            }
        }
    }
}
