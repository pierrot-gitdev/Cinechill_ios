//
//  AuthView.swift
//  Cinechill_iOS
//

import SwiftUI

/// L'authentification — direction « Le Plan ».
///
/// Une seule planche pour cinq étapes. Le logo Cinechill est un plan de salle,
/// pas une illustration : l'écran est donc dessiné comme un relevé. Une grille,
/// deux filets, un tracé, trois valeurs de gris. Rien n'y est posé qui ne serve
/// à lire, à saisir ou à se situer.
///
/// Quatre repères tiennent la composition, identiques d'une étape à l'autre —
/// c'est cette constance, et non un effet, qui fait reconnaître l'application :
/// le plafond, le vide du titre, le premier champ, le plancher des actions. Le
/// bouton principal est ainsi toujours à la même hauteur : **le pouce n'apprend
/// qu'une seule position.**
///
/// Il n'y a plus d'inscription : depuis décembre 2026, on se sert de l'app
/// sans compte, et cet écran ne sert qu'à qui revient avec un email, Apple ou
/// Google (« J'ai déjà un compte », sur l'accueil).
@MainActor
struct AuthView: View {
    @Environment(\.horizontalSizeClass) private var widthClass
    @EnvironmentObject private var authService: AuthService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Step: Equatable {
        case signIn
        /// Demander le lien de réinitialisation.
        case resetRequest
        /// Le lien est parti — formulation neutre, voir `sendPasswordReset`.
        case resetSent
        /// Choisir le nouveau mot de passe, une fois revenu par le lien.
        case resetNew
        case resetDone
    }

    private enum FormField: Hashable {
        case email, password, confirmation
    }

    /// Le code d'action extrait du lien reçu par email. Fourni par l'app, seule
    /// à voir passer les URL entrantes.
    var resetCode: String? = nil
    var onResetCodeConsumed: () -> Void = {}
    /// Le retour à l'accueil. Absent, pas de chevron.
    var onBack: (() -> Void)? = nil

    /// Le code une fois vérifié. L'app oublie le sien aussitôt
    /// (`onResetCodeConsumed`) ; il sert encore à poser le mot de passe.
    @State private var verifiedCode: String?

    @State private var step: Step = .signIn
    @FocusState private var focus: FormField?

    @State private var email = ""
    @State private var password = ""
    @State private var confirmation = ""
    /// Le dernier geste qui a appelé le réseau, pour que « Réessayer » le rejoue.
    @State private var lastAttempt: (() async throws -> Void)?
    @State private var failure: AuthFailure?
    @State private var isWorking = false
    @State private var resendIn = 0

    // MARK: - Corps

    var body: some View {
        ZStack {
            PlanGround().ignoresSafeArea()
            planche
                // Le tracé est un **fond**, jamais un frère : voir `plan`.
                .background { plan }
        }
        .onAppear(perform: adoptResetCode)
        .onChange(of: resetCode) { _, _ in adoptResetCode() }
        // Les replis des erreurs sont des liens (« Mot de passe oublié ? »
        // sous le champ) : on les ouvre ici, dans le parcours, au lieu de
        // laisser l'utilisateur chercher le bouton correspondant.
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == Self.repairScheme else { return .systemAction }
            switch url.host() {
            case "reset":  go(.resetRequest)
            case "signin": go(.signIn)
            default:       break
            }
            return .handled
        })
    }

    /// Le schéma des liens de repli, qui ne sortent jamais de l'écran.
    private static let repairScheme = "cinechill-auth"

    /// La mention sous l'écran de connexion : « Continuer avec Apple » y crée
    /// un compte au premier passage. « Tu acceptes les conditions » sans
    /// pouvoir les lire n'engage personne : les deux mots sont des liens.
    private var signInLegalNotice: AttributedString {
        let terms = LegalPage.terms.url.absoluteString
        let privacy = LegalPage.privacy.url.absoluteString
        return linkedNotice(String(localized: "En continuant avec Apple ou Google, tu acceptes les [conditions d'utilisation](\(terms)) et la [politique de confidentialité](\(privacy)).", bundle: .app))
    }

    private func linkedNotice(_ source: String) -> AttributedString {
        var text = (try? AttributedString(markdown: source)) ?? AttributedString(source)
        for run in text.runs where run.link != nil {
            text[run.range].underlineStyle = .single
            text[run.range].foregroundColor = AuthInk.ink
        }
        return text
    }

    /// Le tracé : le contour du logo, agrandi et sorti du cadre par le haut et
    /// la droite. Ce n'est pas un décor — c'est la même forme que la signature,
    /// à une autre échelle et à un autre poids.
    ///
    /// **Il doit rester posé en `background` de la planche.** Frère dans le
    /// `ZStack`, il pesait sur la mise en page : ses 552 pt de large sont une
    /// taille idéale, et il suffisait que la pile reçoive une proposition
    /// indéterminée — ce qui arrive quand `AuthView` remplace `MainTabView` à la
    /// déconnexion, là où un lancement à froid propose d'emblée la taille de
    /// l'écran — pour que le `ZStack` adopte 552. Le `GeometryReader` de la
    /// planche lisait alors 552, tout le contenu se centrait sur cette largeur,
    /// et l'écran partait 79 pt à gauche, marges comprises. Un fond, lui, reçoit
    /// la taille de ce qu'il habille et ne peut jamais la changer.
    private var plan: some View {
        CinechillPlanOutline()
            .foregroundStyle(Ink.ink.opacity(0.10))
            .frame(width: 552, height: 552)
            .offset(x: 224, y: -186)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var planche: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    signature
                    PlanEdge()

                    VStack(alignment: .leading, spacing: 0) {
                        content(compact: geo.size.height < 640)
                    }
                    .padding(.horizontal, AuthMetrics.margin)
                }
                // Sur iPad, le formulaire garde les proportions d'un téléphone,
                // au milieu : étiré, « Entrer » se retrouvait à une main du
                // mot de passe.
                .frame(minHeight: widthClass.isWide ? min(geo.size.height, 780) : geo.size.height, alignment: .top)
                // Sans quoi la hauteur de l'écran, posée plus bas, passerait
                // au formulaire et l'étirerait quand même.
                .fixedSize(horizontal: false, vertical: true)
                .wideColumn(460)
                .frame(minHeight: geo.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// La bande haute ne porte que la signature. Le mot « Cinechill » y figure
    /// parce qu'on arrive parfois par un lien d'email, sans être passé par le
    /// splash — c'est le seul écran où le nom doit encore être écrit.
    private var signature: some View {
        HStack(spacing: 9) {
            if let onBack, step == .signIn {
                Button(action: onBack) {
                    OnboardingChevron()
                        .stroke(AuthInk.ink, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .frame(width: 10, height: 17)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.9))
                .accessibilityLabel(String(localized: "Retour", bundle: .app))
                .padding(.leading, -14)
            }
            HStack(spacing: 9) {
                CinechillMarkOutline()
                    .foregroundStyle(AuthInk.ink)
                    .frame(width: 20, height: 20)
                Text(verbatim: "Cinechill")
                    .planLabel()
                    .foregroundStyle(AuthInk.ink)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: "Cinechill"))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AuthMetrics.margin)
        .frame(height: AuthMetrics.signatureBand)
    }

    // MARK: - Les cinq étapes

    @ViewBuilder
    private func content(compact: Bool) -> some View {
        let gap = compact ? AuthMetrics.titleGapCompact : AuthMetrics.titleGap

        switch step {
        case .signIn:       signIn(gap: gap, compact: compact)
        case .resetRequest: resetRequest(gap: gap, compact: compact)
        case .resetSent:    resetSent(gap: gap)
        case .resetNew:     resetNew(gap: gap, compact: compact)
        case .resetDone:    resetDone(gap: gap)
        }
    }

    // MARK: Connexion

    @ViewBuilder
    private func signIn(gap: CGFloat, compact: Bool) -> some View {
        title(String(localized: "Connexion", bundle: .app), gap: gap, compact: compact)

        say(String(localized: "Retrouve ta galerie et ta watchlist.", bundle: .app))

        VStack(alignment: .leading, spacing: 32) {
            emailField(contentType: .username, submitLabel: .next) { focus = .password }

            PlanField(
                label: String(localized: "Mot de passe", bundle: .app), text: $password, field: .password, focus: $focus,
                placeholder: "••••••••",
                isSecure: true,
                contentType: .password,
                submitLabel: .go,
                accessory: .action(String(localized: "Oublié ?", bundle: .app)) { go(.resetRequest) },
                error: message(for: .password),
                isDisabled: isWorking,
                onSubmit: { if canSignIn { submit() } }
            )
        }
        .padding(.top, AuthMetrics.formGap)

        Spacer(minLength: 32)

        actions {
            PlanButton(
                title: String(localized: "Entrer", bundle: .app), loadingTitle: String(localized: "Connexion…", bundle: .app),
                isLoading: isWorking,
                // Utilisable dès qu'une adresse plausible et un mot de passe
                // sont là, pas avant : à l'arrivée sur l'écran, le bouton
                // paraissait prêt devant deux champs vides.
                isEnabled: canSignIn,
                action: submit
            )
            doors
            Text(signInLegalNotice)
                .planFont(11)
                .foregroundStyle(AuthInk.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
    }

    private var canSignIn: Bool {
        AuthService.isPlausibleEmail(AuthService.normalize(email)) && !password.isEmpty
    }

    /// Un mot de passe conforme, confirmé à l'identique.
    private var passwordsMatch: Bool {
        PlanCriteria.isAcceptable(password) && !confirmation.isEmpty && confirmation == password
    }

    /// La confirmation est aussi longue que le mot de passe mais diffère : le
    /// bouton reste éteint, et ceci dit pourquoi. Plus courte, c'est une
    /// saisie en cours, on ne la reproche pas.
    private var confirmationMismatch: String? {
        guard !confirmation.isEmpty, confirmation.count >= password.count,
              confirmation != password else { return nil }
        return String(localized: "Les deux mots de passe ne correspondent pas.", bundle: .app)
    }

    // MARK: Réinitialisation — demande

    @ViewBuilder
    private func resetRequest(gap: CGFloat, compact: Bool) -> some View {
        title(String(localized: "Mot de passe\noublié", bundle: .app), gap: gap, compact: compact)

        say(String(localized: "Entre ton email. On t'envoie un lien pour choisir un nouveau mot de passe.", bundle: .app))

        VStack(alignment: .leading, spacing: 32) {
            emailField(contentType: .username, submitLabel: .go, onSubmit: submit)
        }
        .padding(.top, AuthMetrics.formGap)

        Spacer(minLength: 32)

        actions {
            PlanButton(
                title: String(localized: "Envoyer le lien", bundle: .app), loadingTitle: String(localized: "Envoi…", bundle: .app),
                isLoading: isWorking,
                isEnabled: AuthService.isPlausibleEmail(AuthService.normalize(email)),
                action: submit
            )
            PlanSecondaryButton(title: String(localized: "Revenir à la connexion", bundle: .app)) { go(.signIn) }
        }
    }

    // MARK: Réinitialisation — envoyé

    @ViewBuilder
    private func resetSent(gap: CGFloat) -> some View {
        // Formulation au conditionnel : avec la protection contre l'énumération
        // des comptes, Firebase réussit que l'adresse existe ou non. Affirmer
        // l'envoi serait faux une fois sur deux ; dire qu'aucun compte n'existe
        // serait une fuite d'information.
        outcome(
            gap: gap,
            // « Lien envoyé. » affirmait ce que la phrase dessous nuance : on
            // ne sait pas si l'adresse a un compte. On dit quoi faire.
            headline: String(localized: "Regarde tes emails.", bundle: .app),
            detail: String(localized: "Si un compte existe pour \(AuthService.normalize(email)), tu recevras un email dans la minute. Pense à regarder dans tes spams.", bundle: .app)
        )

        Spacer(minLength: 32)

        actions {
            PlanButton(title: String(localized: "Revenir à la connexion", bundle: .app)) { go(.signIn) }
            // Le bouton reste lisible et annonce son délai. Un bouton grisé sans
            // explication est la première cause de tapotement répété — donc de
            // limitation côté serveur.
            PlanSecondaryButton(
                title: resendIn > 0
                    ? String(localized: "Renvoyer dans \(resendIn) s", bundle: .app)
                    : String(localized: "Renvoyer le lien", bundle: .app),
                isEnabled: resendIn == 0 && !isWorking
            ) {
                Task { await resend() }
            }
        }
        .task(id: resendIn) {
            guard resendIn > 0 else { return }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if resendIn > 0 { resendIn -= 1 }
        }
    }

    // MARK: Réinitialisation — nouveau mot de passe

    @ViewBuilder
    private func resetNew(gap: CGFloat, compact: Bool) -> some View {
        title(String(localized: "Nouveau\nmot de passe", bundle: .app), gap: gap, compact: compact)

        if !email.isEmpty {
            say(String(localized: "Pour \(email).", bundle: .app))
        }

        VStack(alignment: .leading, spacing: 26) {
            passwordField(label: String(localized: "Nouveau mot de passe", bundle: .app))

            if PlanCriteria.isAcceptable(password) {
                confirmationField
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.top, AuthMetrics.formGap)
        .animation(AuthMetrics.unfold, value: PlanCriteria.isAcceptable(password))

        Spacer(minLength: 32)

        actions {
            PlanButton(
                title: String(localized: "Enregistrer", bundle: .app), loadingTitle: String(localized: "Enregistrement…", bundle: .app),
                isLoading: isWorking,
                isEnabled: passwordsMatch,
                action: submit
            )
        }
    }

    // MARK: Réinitialisation — fait

    @ViewBuilder
    private func resetDone(gap: CGFloat) -> some View {
        outcome(
            gap: gap,
            headline: String(localized: "Mot de passe modifié.", bundle: .app),
            detail: String(localized: "Tu peux maintenant te connecter avec ton nouveau mot de passe.", bundle: .app)
        )

        Spacer(minLength: 32)

        actions {
            PlanButton(title: String(localized: "Se connecter", bundle: .app)) { go(.signIn) }
        }
    }

    // MARK: - Pièces communes

    private func title(_ value: String, gap: CGFloat, compact: Bool) -> some View {
        Text(value)
            .planFont(compact ? 28 : 34, weight: .light)
            .kerning(compact ? -0.78 : -0.95)     // −0,028 em
            .foregroundStyle(AuthInk.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, gap)
            .accessibilityAddTraits(.isHeader)
    }

    private func say(_ value: String) -> some View {
        Text(value)
            .planFont(14.5)
            .foregroundStyle(AuthInk.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 300, alignment: .leading)
            .padding(.top, 12)
    }

    /// Une réussite : une ligne et un point. Pas d'écran de félicitations, pas
    /// de plein écran — la réussite, c'est de pouvoir continuer.
    private func outcome(gap: CGFloat, headline: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            PlanLight()
                .padding(.top, 9)
            VStack(alignment: .leading, spacing: 12) {
                Text(headline)
                    .planFont(22, weight: .light)
                    .kerning(-0.48)
                    .foregroundStyle(AuthInk.ink)
                Text(detail)
                    .planFont(14)
                    .foregroundStyle(AuthInk.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 290, alignment: .leading)
            }
        }
        .padding(.top, gap)
        .accessibilityElement(children: .combine)
    }

    /// Le bloc d'actions, construit depuis le bas de la zone sûre. La panne
    /// technique s'y installe au-dessus : elle ne vient d'aucun champ, elle ne
    /// se pose donc sur aucun.
    private func actions<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 8) {
            if let failure, failure.field == .form {
                PlanAlert(message: failure.message, retry: retryAction(for: failure))
                    .padding(.bottom, 16)
                    .transition(.opacity)
            }
            content()
        }
        .padding(.bottom, AuthMetrics.floor)
        .animation(AuthMetrics.shift, value: failure)
    }

    /// Les portes tierces. Apple passe devant Google : c'est la position
    /// attendue en revue App Store, et la plus rapide sur iOS.
    private var doors: some View {
        Group {
            PlanSecondaryButton(
                title: String(localized: "Continuer avec Apple", bundle: .app),
                icon: Image(systemName: "apple.logo"),
                isEnabled: !isWorking
            ) {
                Task { await run { try await authService.signInWithApple() } }
            }
            // Le « G » officiel, tiré du SDK Google Sign-In : la charte de
            // Google le demande, et le bouton Apple portait déjà le sien.
            PlanSecondaryButton(
                title: String(localized: "Continuer avec Google", bundle: .app),
                icon: Image("google"),
                isEnabled: !isWorking
            ) {
                Task { await run { try await authService.signInWithGoogle() } }
            }
        }
    }

    // MARK: - Champs

    private func emailField(
        contentType: UITextContentType,
        submitLabel: SubmitLabel,
        onSubmit: @escaping () -> Void = {}
    ) -> some View {
        PlanField(
            label: String(localized: "Email", bundle: .app), text: $email, field: .email, focus: $focus,
            keyboard: .emailAddress,
            contentType: contentType,
            submitLabel: submitLabel,
            error: message(for: .email),
            isDisabled: isWorking,
            onSubmit: onSubmit
        )
    }

    private func passwordField(label: String = String(localized: "Mot de passe", bundle: .app)) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PlanField(
                label: label, text: $password, field: .password, focus: $focus,
                placeholder: "••••••••",
                isSecure: true,
                contentType: .newPassword,
                error: message(for: .password),
                isDisabled: isWorking,
                // « Suivant » ne mène au champ « Confirmer » que s'il existe.
                onSubmit: { if PlanCriteria.isAcceptable(password) { focus = .confirmation } else { submit() } }
            )
            // Dès que le champ prend la main, et tant qu'il porte quelque
            // chose : les exigences se lisent avant la première lettre, pas
            // après un refus.
            if message(for: .password) == nil, focus == .password || !password.isEmpty {
                PlanCriteria(password: password)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(AuthMetrics.unfold, value: focus == .password || !password.isEmpty)
    }

    private var confirmationField: some View {
        PlanField(
            label: String(localized: "Confirmer", bundle: .app), text: $confirmation, field: .confirmation, focus: $focus,
            placeholder: "••••••••",
            isSecure: true,
            contentType: .newPassword,
            submitLabel: .go,
            // Le point paraît dès que les deux valeurs correspondent, sans
            // attendre la validation. Tant qu'elles diffèrent, rien ne
            // s'affiche : on ne reproche pas une saisie inachevée.
            accessory: !confirmation.isEmpty && confirmation == password ? .light : .none,
            error: message(for: .confirmation) ?? confirmationMismatch,
            isDisabled: isWorking,
            onSubmit: { if passwordsMatch { submit() } }
        )
        .animation(AuthMetrics.shift, value: confirmation == password)
    }

    // MARK: - Erreurs

    /// Une erreur ne s'affiche que sous le champ qu'elle concerne. Celles qui ne
    /// viennent d'aucune saisie portent `.form` et vivent au-dessus des actions.
    private func message(for field: AuthField) -> String? {
        guard let failure, failure.field == field else { return nil }
        return failure.message + repair(failure.repair)
    }

    private func repair(_ repair: AuthRepair?) -> String {
        switch repair {
        // Des liens, et non du gras : un mot mis en avant qu'on ne peut pas
        // toucher promet un geste qu'il ne tient pas. Voir `openURL` plus haut.
        case .resetPassword: return String(localized: " [Mot de passe oublié ?](cinechill-auth://reset)", bundle: .app)
        case .signIn:        return String(localized: " [Se connecter](cinechill-auth://signin) ?", bundle: .app)
        case nil:            return ""
        }
    }

    // MARK: - Navigation

    private func go(_ next: Step) {
        guard step != next else { return }
        focus = nil
        failure = nil

        // Le mot de passe ne survit jamais à un changement d'étape : le garder
        // d'un écran à l'autre n'apporte rien et le laisse traîner en mémoire.
        password = ""
        confirmation = ""

        withAnimation(.easeInOut(duration: 0.22)) { step = next }
    }

    private func adoptResetCode() {
        guard let code = resetCode, !code.isEmpty, step != .resetNew else { return }
        Task {
            isWorking = true
            defer { isWorking = false }
            do {
                email = try await authService.verifyResetCode(code)
                verifiedCode = code
                password = ""
                confirmation = ""
                failure = nil
                withAnimation(.easeInOut(duration: 0.22)) { step = .resetNew }
            } catch {
                // Lien expiré ou déjà servi : on le dit, et on propose d'en
                // redemander un. Jamais de cul-de-sac.
                failure = (error as? AuthFailure)
                    ?? .form(String(localized: "Ce lien a expiré ou a déjà servi.", bundle: .app))
                withAnimation(.easeInOut(duration: 0.22)) { step = .resetRequest }
            }
            onResetCodeConsumed()
        }
    }

    // MARK: - Soumission

    private func submit() {
        guard !isWorking else { return }
        // `Task` détachée du cycle de vie de la vue : à la connexion, l'état
        // d'authentification bascule et cette vue disparaît.
        Task { await run(perform) }
    }

    /// Une seule enveloppe pour tout ce qui appelle le réseau : elle tient
    /// l'indicateur d'attente et le rapport d'erreur, si bien qu'aucun appelant
    /// ne peut oublier l'un des deux.
    private func run(_ work: @escaping () async throws -> Void) async {
        guard !isWorking else { return }
        lastAttempt = work
        isWorking = true
        failure = nil
        defer { isWorking = false }

        do {
            try await work()
        } catch let error as AuthFailure {
            report(error)
        } catch {
            report(AuthFailure(field: .form, message: error.localizedDescription, isRetryable: true))
        }
    }

    /// Une propriété typée plutôt qu'un ternaire mêlant `nil` et une méthode,
    /// que le solveur de types ne sait pas toujours résoudre dans un `body`.
    private func retryAction(for failure: AuthFailure) -> (() -> Void)? {
        guard failure.isRetryable else { return nil }
        return { retryLast() }
    }

    /// « Réessayer » rejoue le geste qui a échoué, pas le formulaire : après un
    /// refus d'Apple, renvoyer un e-mail vide reprocherait une adresse absente.
    private func retryLast() {
        guard let lastAttempt else { return }
        Task { await run(lastAttempt) }
    }

    private static var passwordRule: String {
        String(localized: "Il faut 8 caractères et une majuscule ou un chiffre", bundle: .app)
    }

    private func perform() async throws {
        switch step {
        case .signIn:
            focus = nil
            try await authService.signIn(email: email, password: password)

        case .resetRequest:
            focus = nil
            try await authService.sendPasswordReset(email: email)
            resendIn = 45
            withAnimation(.easeInOut(duration: 0.22)) { step = .resetSent }

        case .resetNew:
            try await runResetNew()

        case .resetSent, .resetDone:
            break
        }
    }

    private func runResetNew() async throws {
        guard let code = verifiedCode else {
            throw AuthFailure(field: .form, message: String(localized: "Ce lien a expiré ou a déjà servi.", bundle: .app))
        }
        guard PlanCriteria.isAcceptable(password) else {
            throw AuthFailure(field: .password, message: Self.passwordRule)
        }
        guard confirmation == password else {
            confirmation = ""
            throw AuthFailure(
                field: .confirmation,
                message: String(localized: "Les deux mots de passe ne correspondent pas.", bundle: .app)
            )
        }

        focus = nil
        try await authService.confirmPasswordReset(code: code, newPassword: password)
        password = ""
        confirmation = ""
        Haptics.success()
        withAnimation(.easeInOut(duration: 0.22)) { step = .resetDone }
    }

    private func resend() async {
        guard resendIn == 0 else { return }
        await run {
            try await authService.sendPasswordReset(email: email)
            resendIn = 45
        }
    }

    /// Une seule vibration par soumission ratée, jamais une par champ : trois
    /// d'affilée se lisent comme une panne de l'appareil.
    private func report(_ error: AuthFailure) {
        Haptics.warning()
        // Le focus clavier bouge, pas celui de VoiceOver : l'erreur se dit.
        AccessibilityNotification.Announcement(error.message).post()
        withAnimation(AuthMetrics.shift) { failure = error }

        switch error.field {
        case .email:        focus = .email
        case .password:     focus = .password
        case .confirmation: focus = .confirmation
        case .name, .handle, .form: break
        }
    }
}

#Preview("Authentification") {
    AuthView(onBack: {})
        .environmentObject(AuthService())
}
