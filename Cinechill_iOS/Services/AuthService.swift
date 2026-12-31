//
//  AuthService.swift
//  Cinechill_iOS
//

import AuthenticationServices
import Foundation
import Combine
import FirebaseCore
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif
import UIKit

// MARK: - L'erreur, rattachée à un champ

/// Le champ que l'utilisateur doit corriger. `form` désigne les pannes qui ne
/// viennent d'aucune saisie — réseau, quota, compte désactivé : elles se posent
/// au-dessus des actions, pas sous un champ.
///
/// `nonisolated` : sans ça, hériterait de l'isolation MainActor par défaut du
/// projet (`SWIFT_DEFAULT_ACTOR_ISOLATION`), et sa conformance `Equatable`
/// deviendrait inutilisable dans le moindre contexte `nonisolated` du module.
///
/// L'`==` est écrit à la main plutôt que synthétisé : sur ce toolchain, la
/// synthèse ne propage pas toujours `nonisolated` au witness généré quand
/// l'isolation par défaut du projet est `MainActor`, ce qui laisse échapper
/// la même erreur malgré le `nonisolated` posé sur le type.
nonisolated enum AuthField: Equatable {
    case name
    case handle
    case email
    case password
    case confirmation
    case form

    nonisolated static func == (lhs: AuthField, rhs: AuthField) -> Bool {
        switch (lhs, rhs) {
        case (.name, .name), (.handle, .handle), (.email, .email),
             (.password, .password), (.confirmation, .confirmation),
             (.form, .form):
            return true
        default:
            return false
        }
    }
}

/// Le geste de réparation proposé dans la phrase d'erreur. Une erreur qui dit
/// ce qui ne va pas sans dire quoi faire oblige l'utilisateur à deviner.
///
/// Voir la note sur `AuthField` — même raison pour l'`==` manuel.
nonisolated enum AuthRepair: Equatable {
    case resetPassword
    case signIn

    nonisolated static func == (lhs: AuthRepair, rhs: AuthRepair) -> Bool {
        switch (lhs, rhs) {
        case (.resetPassword, .resetPassword), (.signIn, .signIn):
            return true
        default:
            return false
        }
    }
}

/// Une panne d'authentification, telle que l'écran doit la montrer.
///
/// Firebase renvoie des messages anglais et techniques ; les afficher tels
/// quels, c'est faire lire à l'utilisateur un code d'erreur en prose. On les
/// traduit ici une fois pour toutes, et surtout on les **rattache à un champ** :
/// c'est ce rattachement, pas la formulation, qui rend une erreur réparable.
nonisolated struct AuthFailure: LocalizedError, Equatable {
    let field: AuthField
    let message: String
    var repair: AuthRepair?
    /// Vrai quand recommencer le même geste peut réussir : une panne réseau,
    /// un refus d'Apple. Faux pour un lien expiré ou un compte désactivé, où
    /// « Réessayer » ne mènerait nulle part.
    var isRetryable = false
    /// L'adresse d'un compte à mot de passe qu'on vient de trouver en voulant
    /// rattacher Google ou Apple : la feuille propose d'y entrer. Vide quand
    /// Firebase ne la dit pas.
    var existingEmail: String?

    var errorDescription: String? { message }

    static func form(_ message: String) -> AuthFailure {
        AuthFailure(field: .form, message: message)
    }

    // Manuel pour la même raison que `AuthField`/`AuthRepair` : la synthèse
    // ne propage pas toujours `nonisolated` au witness généré.
    nonisolated static func == (lhs: AuthFailure, rhs: AuthFailure) -> Bool {
        lhs.field == rhs.field
            && lhs.message == rhs.message
            && lhs.repair == rhs.repair
            && lhs.isRetryable == rhs.isRetryable
            && lhs.existingEmail == rhs.existingEmail
    }
}

@MainActor
final class AuthService: ObservableObject {
#if canImport(FirebaseAuth)
    @Published private(set) var firebaseUser: FirebaseAuth.User?
#else
    @Published private(set) var firebaseUser: Any?
#endif
    @Published private(set) var isInitializing = true

    /// Conservé pour les écrans qui affichent encore une panne globale (réglages,
    /// déconnexion). Le parcours d'authentification, lui, lit `AuthFailure`.
    @Published private(set) var errorMessage: String?

#if canImport(FirebaseAuth)
    private var authStateHandle: AuthStateDidChangeListenerHandle?
#endif

    /// La clé de récupération ne se tente qu'une fois d'elle-même, au
    /// lancement. L'accueil propose ensuite de réessayer.
    private var triedRestore = false

    /// Ce téléphone a la clé d'une galerie, et le serveur n'a pas répondu.
    @Published private(set) var missedRestore = false

    /// Une réunion de deux comptes est en cours : on garde à l'écran celui du
    /// téléphone jusqu'à ce qu'elle soit réglée (`completeMerge`).
    private var holdsUser = false

    /// Le compte vient d'être créé par « C'est parti » : l'onboarding s'ouvre
    /// tout de suite, sans attendre une galerie qu'on sait vide.
    private var isBrandNew = false

    /// Vrai une seule fois, pour le compte qui vient d'être créé.
    func takeBrandNew() -> Bool {
        defer { isBrandNew = false }
        return isBrandNew
    }

    /// L'identifiant du compte connecté. Ce qui dépend du compte se règle
    /// dessus, et non sur `isAuthenticated` : passer d'un compte à un autre
    /// sur le même téléphone laisse `isAuthenticated` à vrai de bout en bout.
    var currentUID: String? {
#if canImport(FirebaseAuth)
        firebaseUser?.uid
#else
        nil
#endif
    }

    var isAuthenticated: Bool {
#if canImport(FirebaseAuth)
        firebaseUser != nil
#else
        false
#endif
    }

    /// Le compte créé par « C'est parti », que rien ne rattache encore à
    /// Apple ou Google. Ses films vivent sur le serveur comme ceux de tout
    /// compte ; seule la clé de la session est sur le téléphone.
    var isAnonymous: Bool {
#if canImport(FirebaseAuth)
        firebaseUser.map { Self.isUnsaved($0) } ?? false
#else
        false
#endif
    }

#if canImport(FirebaseAuth)
    /// Rien ne garde ce compte : ni Apple, ni Google, ni email. On ne lit pas
    /// `User.isAnonymous`, faux pour un compte rouvert par la clé de
    /// récupération (`SessionRestore`) : la session vient alors d'un jeton du
    /// serveur, et la personne ne pourrait plus sauvegarder ses films.
    private static func isUnsaved(_ user: FirebaseAuth.User) -> Bool {
        user.providerData.isEmpty && (user.email ?? "").isEmpty
    }
#endif

    /// Ce qui garde les films d'un compte sauvegardé, pour la ligne des
    /// réglages. Apple d'abord : un compte qui porte les deux s'y est
    /// d'abord rattaché.
    var savedWith: SavedWith? {
#if canImport(FirebaseAuth)
        let providers = Set(firebaseUser?.providerData.map(\.providerID) ?? [])
        if providers.contains("apple.com") { return .apple }
        if providers.contains("google.com") { return .google }
        if providers.contains("password") { return .email }
#endif
        return nil
    }

    enum SavedWith { case apple, google, email }

    init() {
#if canImport(FirebaseAuth)
        // L'écouteur attend que la session ait rejoint le trousseau partagé
        // (`SharedAuth`). Au premier lancement de la version qui l'apporte,
        // `currentUser` passe un instant par `nil` : écouter plus tôt
        // montrerait l'écran de connexion à quelqu'un de connecté.
        Task { @MainActor [weak self] in
            await SharedAuth.ready()
            guard let self else { return }
            self.authStateHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
                guard let self else { return }
                Task { @MainActor in
                    // Aucune session au lancement : un nouvel iPhone, ou une
                    // réinstallation. Avant l'accueil, la clé du trousseau
                    // (`SessionRestore`). Si elle ouvre une session, l'écouteur
                    // repasse avec le compte, et l'accueil ne se montre pas.
                    if user == nil, self.isInitializing {
                        // Un second appel pendant la reprise : c'est elle qui
                        // conclura.
                        guard !self.triedRestore else { return }
                        self.triedRestore = true
                        switch await SessionRestore.restore() {
                        case .opened: return
                        case .nothing: break
                        case .unreachable: self.missedRestore = true
                        }
                    }
                    guard !self.holdsUser else { return }
                    // L'état du moment, et non celui de l'appel : deux
                    // changements rapprochés arrivent dans le désordre.
                    self.firebaseUser = Auth.auth().currentUser
                    self.isInitializing = false
                }
            }
        }
#else
        isInitializing = false
#endif
    }

    deinit {
#if canImport(FirebaseAuth)
        if let authStateHandle {
            Auth.auth().removeStateDidChangeListener(authStateHandle)
        }
#endif
    }


    // MARK: - Connexion et création

    func signIn(email: String, password: String) async throws {
        let address = Self.normalize(email)
        guard Self.isPlausibleEmail(address) else {
            throw fail(AuthFailure(field: .email, message: String(localized: "Cette adresse n'est pas valide.", bundle: .app)))
        }
        guard !password.isEmpty else {
            throw fail(AuthFailure(field: .password, message: String(localized: "Saisis ton mot de passe.", bundle: .app)))
        }

#if canImport(FirebaseAuth)
        do {
            _ = try await Auth.auth().signIn(withEmail: address, password: password)
            errorMessage = nil
        } catch {
            throw fail(Self.translate(error, during: .signIn))
        }
#else
        throw fail(Self.sdkMissing)
#endif
    }

    /// Reporte un nom sur le compte Firebase (celui qu'Apple donne à la
    /// première autorisation). Le profil public, lui, est écrit par
    /// `SocialStore` : les deux sont distincts et le restent.
    func updateDisplayName(_ name: String) async {
#if canImport(FirebaseAuth)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let user = Auth.auth().currentUser else { return }
        let request = user.createProfileChangeRequest()
        request.displayName = trimmed
        try? await request.commitChanges()
#endif
    }

    /// « Retrouver mes films » : la reprise manquée au lancement. Réussie,
    /// l'écouteur de session ouvre les onglets. Vrai si le serveur a répondu,
    /// que la galerie existe encore ou non.
    func retryRestore() async -> Bool {
#if canImport(FirebaseAuth)
        let outcome = await SessionRestore.restore()
        if outcome == .nothing { missedRestore = false }
        return outcome != .unreachable
#else
        return true
#endif
    }

    // MARK: - Sans compte

    /// « C'est parti » : un compte sans email ni mot de passe, créé en
    /// silence. Il a son identifiant et ses données sur le serveur comme
    /// n'importe quel compte ; la personne n'a rien à saisir.
    func startAnonymously() async throws {
#if canImport(FirebaseAuth)
        // Avant l'appel : l'écouteur ouvre les onglets dès que la session existe.
        isBrandNew = true
        do {
            _ = try await Auth.auth().signInAnonymously()
            errorMessage = nil
        } catch {
            isBrandNew = false
            throw fail(Self.translate(error, during: .signIn))
        }
#else
        throw fail(Self.sdkMissing)
#endif
    }

    // MARK: - Sauvegarder mes films

    enum SaveProvider { case apple, google }

    /// Ce que donne « Sauvegarder mes films ».
    enum SaveOutcome {
        /// Les films sont rattachés à Apple ou Google.
        case saved
        /// La feuille Apple ou Google a été refermée.
        case cancelled
        /// Ce compte Apple ou Google a déjà une galerie : on demande avant
        /// d'y ajouter les films du téléphone.
        case merge(AccountMerge)
    }

    /// Rattache le compte du téléphone à Apple ou Google, sans changer
    /// d'identifiant : la galerie reste où elle est, et se retrouvera sur un
    /// autre téléphone.
    ///
    /// Si ce compte Apple ou Google sert déjà à un compte Cinechill, Firebase
    /// refuse le rattachement. On ouvre alors ce compte à côté, sans quitter
    /// celui du téléphone (`AccountMerge`) : la personne choisit ensuite de
    /// réunir les deux galeries (`completeMerge`) ou de rester où elle est
    /// (`cancelMerge`). Quand l'une des deux galeries est vide et que le
    /// téléphone n'a pas de pseudo, il n'y a rien à demander : on réunit tout
    /// de suite.
    func saveFilms(with provider: SaveProvider) async throws -> SaveOutcome {
#if canImport(FirebaseAuth)
        guard let phone = Auth.auth().currentUser, Self.isUnsaved(phone) else { return .saved }
        var apple: AppleSignInCoordinator.Result?
        let credential: AuthCredential
        do {
            switch provider {
            case .apple:
                let result = try await AppleSignInCoordinator().run()
                apple = result
                credential = Self.credential(for: result)
            case .google:
#if canImport(GoogleSignIn)
                guard let google = try await googleCredential() else { return .cancelled }
                credential = google
#else
                throw Self.sdkMissing
#endif
            }
        } catch let error as ASAuthorizationError {
            guard error.code != .canceled else { return .cancelled }
            throw fail(Self.appleFailure)
        } catch let failure as AuthFailure {
            throw fail(failure)
        } catch {
            throw fail(Self.translate(error, during: .link))
        }

        do {
            let result = try await phone.link(with: credential)
            if let apple { await adoptAppleName(apple, for: result.user) }
            // Même utilisateur, même identifiant : l'écouteur de connexion ne
            // se déclenche pas. On republie pour que les écrans voient que le
            // compte n'est plus anonyme.
            firebaseUser = Auth.auth().currentUser
            errorMessage = nil
            return .saved
        } catch let error as NSError where error.code == AuthErrorCode.credentialAlreadyInUse.rawValue {
            // Le jeton d'Apple ne sert qu'une fois : Firebase en rend un neuf
            // pour entrer dans le compte existant.
            let existing = error.userInfo[AuthErrors.userInfoUpdatedCredentialKey] as? AuthCredential ?? credential
            return try await openExistingAccount(with: existing, keeping: phone)
        } catch let failure as AuthFailure {
            throw fail(failure)
        } catch {
            throw fail(Self.translate(error, during: .link))
        }
#else
        throw fail(Self.sdkMissing)
#endif
    }

    /// « J'ai déjà un compte avec un email » : entrer dans un ancien compte à
    /// mot de passe depuis l'app, sans quitter celui du téléphone. La suite est
    /// celle d'Apple et de Google.
    func saveFilms(email: String, password: String) async throws -> SaveOutcome {
        let address = Self.normalize(email)
        guard Self.isPlausibleEmail(address) else {
            throw fail(AuthFailure(field: .email, message: String(localized: "Cette adresse n'est pas valide.", bundle: .app)))
        }
        guard !password.isEmpty else {
            throw fail(AuthFailure(field: .password, message: String(localized: "Saisis ton mot de passe.", bundle: .app)))
        }
#if canImport(FirebaseAuth)
        guard let phone = Auth.auth().currentUser, Self.isUnsaved(phone) else { return .saved }
        let credential = EmailAuthProvider.credential(withEmail: address, password: password)
        let merge: AccountMerge
        do {
            merge = try await AccountMerge.open(with: credential, phone: phone)
        } catch {
            // Rien n'est ouvert : l'erreur vient de l'adresse, du mot de passe
            // ou du réseau, et se dit sous le bon champ.
            AccountMerge.close()
            throw fail(Self.translate(error, during: .signIn))
        }
        return try await settle(merge)
#else
        throw fail(Self.sdkMissing)
#endif
    }

#if canImport(FirebaseAuth)
    private func openExistingAccount(with credential: AuthCredential, keeping phone: FirebaseAuth.User) async throws -> SaveOutcome {
        let merge: AccountMerge
        do {
            merge = try await AccountMerge.open(with: credential, phone: phone)
        } catch {
            AccountMerge.close()
            throw fail(Self.mergeFailure)
        }
        return try await settle(merge)
    }

    /// Le compte retrouvé est ouvert : on demande, ou on réunit tout de suite.
    private func settle(_ merge: AccountMerge) async throws -> SaveOutcome {
        do {
            try await merge.preview()
        } catch {
            AccountMerge.close()
            throw fail(Self.mergeFailure)
        }
        guard !merge.needsAnswer else { return .merge(merge) }
        try await completeMerge(merge)
        return .saved
    }
#endif

    /// « Réunir mes films » : le serveur ajoute les films du téléphone au
    /// compte retrouvé, puis efface le compte du téléphone. L'app passe alors
    /// dans le compte retrouvé.
    func completeMerge(_ merge: AccountMerge) async throws {
#if canImport(FirebaseAuth)
        // Le compte du téléphone est effacé avant que l'app n'entre dans
        // l'autre : entre les deux, elle n'a plus de session, et montrerait
        // l'accueil un instant.
        holdsUser = true
        defer { publishUser() }
        do {
            try await merge.commit()
            try await enter(merge)
        } catch {
            throw fail(Self.mergeFailure)
        }
#endif
    }

    /// « Annuler » : le compte du téléphone reste tel qu'il était.
    ///
    /// Après une réunion restée sans réponse, on s'assure d'abord que ce
    /// compte existe encore. S'il est parti, ses films sont dans l'autre : on
    /// y entre. Si on ne peut pas le savoir, on le dit et on ne bouge pas.
    func cancelMerge(_ merge: AccountMerge) async throws {
#if canImport(FirebaseAuth)
        holdsUser = true
        defer { publishUser() }
        switch await merge.phoneState() {
        case .alive:
            AccountMerge.close()
        case .gone:
            do {
                try await enter(merge)
            } catch {
                throw fail(Self.mergeFailure)
            }
        case .unknown:
            throw fail(Self.mergeFailure)
        }
#endif
    }

#if canImport(FirebaseAuth)
    private func enter(_ merge: AccountMerge) async throws {
        try await Auth.auth().updateCurrentUser(merge.existing)
        // Les réglages de notification sont rangés par compte sur le
        // téléphone : sans ça, ceux qu'on avait coupés se rallumaient.
        NotificationPreference.carry(from: merge.phone.uid, to: merge.existing.uid)
        AccountMerge.close()
        SessionRestore.forget(uid: merge.phone.uid)
        errorMessage = nil
    }

    /// Montre le compte ouvert, une fois la réunion réglée.
    private func publishUser() {
        holdsUser = false
        firebaseUser = Auth.auth().currentUser
    }
#endif

    /// Calculée : un `static let` fige sa chaîne dans la langue du premier accès.
    private static var mergeFailure: AuthFailure {
        AuthFailure(
            field: .form,
            message: String(localized: "On n'a pas pu réunir tes films. Vérifie ta connexion et réessaie.", bundle: .app),
            isRetryable: true
        )
    }

    // MARK: - Mot de passe oublié

    /// Demande l'envoi du lien de réinitialisation.
    ///
    /// Ne dit jamais si l'adresse existe, et ne le peut pas : avec la protection
    /// contre l'énumération des comptes activée (elle l'est par défaut), Firebase
    /// réussit dans les deux cas. L'écran de confirmation est donc formulé au
    /// conditionnel — ce n'est pas une prudence de rédaction, c'est la vérité de
    /// ce que l'appel garantit.
    func sendPasswordReset(email: String) async throws {
        let address = Self.normalize(email)
        guard Self.isPlausibleEmail(address) else {
            throw fail(AuthFailure(field: .email, message: String(localized: "Cette adresse n'est pas valide.", bundle: .app)))
        }

#if canImport(FirebaseAuth)
        do {
            try await Auth.auth().sendPasswordReset(withEmail: address)
            errorMessage = nil
        } catch {
            throw fail(Self.translate(error, during: .reset))
        }
#else
        throw fail(Self.sdkMissing)
#endif
    }

    /// Vérifie le code reçu par email et renvoie l'adresse concernée, qu'on
    /// affiche sur l'écran de saisie : sans elle, on demande un mot de passe
    /// sans dire pour quel compte.
    @discardableResult
    func verifyResetCode(_ code: String) async throws -> String {
#if canImport(FirebaseAuth)
        do {
            let email = try await Auth.auth().verifyPasswordResetCode(code)
            errorMessage = nil
            return email
        } catch {
            throw fail(Self.translate(error, during: .reset))
        }
#else
        throw fail(Self.sdkMissing)
#endif
    }

    /// Applique le nouveau mot de passe.
    ///
    /// Ne connecte pas l'utilisateur — c'est le comportement de Firebase, et
    /// c'est pourquoi l'écran de réussite renvoie vers la connexion plutôt que
    /// vers l'application.
    func confirmPasswordReset(code: String, newPassword: String) async throws {
        guard newPassword.count >= 8 else {
            throw fail(AuthFailure(field: .password, message: String(localized: "8 caractères au minimum.", bundle: .app)))
        }
#if canImport(FirebaseAuth)
        do {
            try await Auth.auth().confirmPasswordReset(withCode: code, newPassword: newPassword)
            errorMessage = nil
        } catch {
            throw fail(Self.translate(error, during: .reset))
        }
#else
        throw fail(Self.sdkMissing)
#endif
    }

    /// Extrait le code d'action d'un lien de réinitialisation.
    ///
    /// Ne renvoie un code que si le mode est bien `resetPassword` : le même
    /// paramètre `oobCode` sert aussi à la vérification d'adresse, et confondre
    /// les deux mènerait l'utilisateur sur un écran qui ne peut pas aboutir.
    ///
    /// - Important: pour que ce chemin soit atteint, il faut une URL d'action
    ///   personnalisée dans la console Firebase **et** un lien universel déclaré
    ///   dans les entitlements. Sans cette configuration, Firebase ouvre sa page
    ///   web et le parcours s'arrête à l'écran « lien envoyé ».
    nonisolated static func passwordResetCode(from url: URL) -> String? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return nil
        }
        let value = { (name: String) in items.first { $0.name == name }?.value }
        guard value("mode") == "resetPassword" else { return nil }
        guard let code = value("oobCode"), !code.isEmpty else { return nil }
        return code
    }

    // MARK: - Apple

    /// La règle 4.8 de l'App Store impose une option de connexion respectueuse
    /// de la vie privée dès lors qu'une connexion tierce est proposée — et
    /// Google Sign-In est déjà en place.
    ///
    /// Apple ne transmet le nom qu'à la toute première autorisation : on le
    /// reporte donc immédiatement sur le compte, faute de quoi il est perdu
    /// pour de bon. Le pseudo, lui, reste à choisir dans le profil : aucun
    /// fournisseur tiers n'en fournit.
    func signInWithApple() async throws {
#if canImport(FirebaseAuth)
        do {
            let apple = try await AppleSignInCoordinator().run()
            let user = try await openKnownAccount(
                with: Self.credential(for: apple),
                appleCode: apple.authorizationCode,
                orElse: String(localized: "Aucun compte Cinechill avec ce compte Apple. Essaie avec Google ou ton email.", bundle: .app)
            )
            errorMessage = nil
            await adoptAppleName(apple, for: user)
        } catch let error as ASAuthorizationError {
            // Un refus de la feuille n'est pas une panne : on ne laisse pas un
            // bandeau d'erreur derrière un geste volontaire.
            guard error.code != .canceled else { return }
            // Tout le reste vient d'Apple, jamais de Firebase, et surtout pas du
            // réseau : `translate` ne connaît que des codes Firebase et ferait
            // tomber ceux-ci dans son message générique de serveur injoignable,
            // qui a déjà coûté une recherche de panne réseau inexistante. Le
            // code 1000 se lit « unknown » mais n'a en pratique que deux causes :
            // la capacité Sign In with Apple absente de la cible, ou aucun
            // compte iCloud sur l'appareil.
            throw fail(Self.appleFailure)
        } catch let failure as AuthFailure {
            throw fail(failure)
        } catch {
            throw fail(Self.translate(error, during: .signIn))
        }
#else
        throw fail(Self.sdkMissing)
#endif
    }

#if canImport(FirebaseAuth)
    /// « J'ai déjà un compte » n'en crée jamais un. Apple ou Google ouvrent un
    /// compte neuf à qui n'en avait pas : la personne inscrite avec l'autre
    /// arrivait dans une app vide, sans savoir pourquoi. Ce compte-là est
    /// effacé aussitôt, et on lui dit d'essayer autrement.
    private func openKnownAccount(
        with credential: AuthCredential,
        appleCode: String? = nil,
        orElse message: String
    ) async throws -> FirebaseAuth.User {
        // Les onglets n'ont pas à s'ouvrir sur un compte qu'on va effacer.
        holdsUser = true
        defer { publishUser() }
        let result = try await Auth.auth().signIn(with: credential)
        guard result.additionalUserInfo?.isNewUser == true else { return result.user }
        // Apple ne donne le nom qu'à la première autorisation : la retirer le
        // laisse disponible pour plus tard.
        if let appleCode { try? await Auth.auth().revokeToken(withAuthorizationCode: appleCode) }
        do {
            try await result.user.delete()
        } catch {
            // Effacé ou non, on n'y reste pas.
            try? Auth.auth().signOut()
        }
        throw AuthFailure.form(message)
    }

    private static func credential(for apple: AppleSignInCoordinator.Result) -> AuthCredential {
        OAuthProvider.appleCredential(
            withIDToken: apple.identityToken,
            rawNonce: apple.rawNonce,
            fullName: apple.fullName
        )
    }

    /// Apple ne transmet le nom qu'à la toute première autorisation : on le
    /// reporte tout de suite sur le compte, faute de quoi il est perdu.
    private func adoptAppleName(_ apple: AppleSignInCoordinator.Result, for user: FirebaseAuth.User) async {
        guard user.displayName?.isEmpty != false, let components = apple.fullName else { return }
        let name = PersonNameComponentsFormatter.localizedString(from: components, style: .default)
        await updateDisplayName(name)
    }
#endif

    /// Calculée : un `static let` fige sa chaîne dans la langue du premier accès.
    private static var appleFailure: AuthFailure {
        AuthFailure(
            field: .form,
            message: String(
                localized: "La connexion Apple a échoué. Vérifie que tu es connecté à iCloud sur cet appareil.",
                bundle: .app
            ),
            isRetryable: true
        )
    }

    /// Retire à Cinechill l'autorisation « Se connecter avec Apple », juste
    /// avant la suppression du compte.
    ///
    /// Effacer l'utilisateur Firebase ne suffit pas : l'app resterait listée
    /// dans « Apps utilisant l'identifiant Apple » des réglages iOS. La règle
    /// 5.1.1(v) de l'App Store demande la révocation, et Firebase ne la fait
    /// qu'à partir d'un code d'autorisation frais, d'où la feuille Apple
    /// rouverte ici. Côté console Firebase, le fournisseur Apple doit porter la
    /// configuration du flux OAuth (Services ID, Team ID, Key ID, clé privée).
    ///
    /// - Returns: `false` si la personne a refermé la feuille Apple : elle a
    ///   renoncé, la suppression s'arrête là.
    func revokeAppleAuthorizationIfNeeded() async -> Bool {
#if canImport(FirebaseAuth)
        guard let user = Auth.auth().currentUser,
              user.providerData.contains(where: { $0.providerID == "apple.com" })
        else { return true }
        do {
            let apple = try await AppleSignInCoordinator().run()
            guard let code = apple.authorizationCode else { return true }
            try await Auth.auth().revokeToken(withAuthorizationCode: code)
        } catch let error as ASAuthorizationError where error.code == .canceled {
            return false
        } catch {
            // Une révocation ratée ne doit pas retenir des données que la
            // personne a demandé d'effacer : la suppression passe avant.
        }
#endif
        return true
    }

    // MARK: - Google

    func signInWithGoogle() async throws {
#if canImport(FirebaseAuth) && canImport(GoogleSignIn)
        do {
            guard let credential = try await googleCredential() else { return }
            _ = try await openKnownAccount(
                with: credential,
                orElse: String(localized: "Aucun compte Cinechill avec ce compte Google. Essaie avec Apple ou ton email.", bundle: .app)
            )
            errorMessage = nil
        } catch let failure as AuthFailure {
            throw fail(failure)
        } catch {
            throw fail(Self.translate(error, during: .signIn))
        }
#else
        throw fail(Self.sdkMissing)
#endif
    }

#if canImport(FirebaseAuth) && canImport(GoogleSignIn)
    /// La feuille Google, jusqu'au jeton que Firebase attend. `nil` quand la
    /// personne l'a refermée : un geste volontaire, pas une panne.
    private func googleCredential() async throws -> AuthCredential? {
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            throw AuthFailure.form(String(localized: "La connexion avec Google n'est pas disponible pour le moment.", bundle: .app))
        }
        guard let rootViewController = Self.rootViewController else {
            throw AuthFailure(
                field: .form,
                message: String(localized: "On n'a pas pu ouvrir la connexion avec Google.", bundle: .app),
                isRetryable: true
            )
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)

        let result: GIDSignInResult
        do {
            result = try await GIDSignIn.sharedInstance.signIn(withPresenting: rootViewController)
        } catch {
            // L'annulation de la feuille Google n'est pas une panne : on ne
            // laisse pas un bandeau d'erreur derrière un geste volontaire.
            if (error as NSError).code == GIDSignInError.Code.canceled.rawValue { return nil }
            throw error
        }
        guard let idToken = result.user.idToken?.tokenString else {
            throw AuthFailure(
                field: .form,
                message: String(localized: "Google n'a pas terminé la connexion.", bundle: .app),
                isRetryable: true
            )
        }
        return GoogleAuthProvider.credential(
            withIDToken: idToken,
            accessToken: result.user.accessToken.tokenString
        )
    }
#endif

    // MARK: - Traduction

    private enum Operation { case signIn, link, reset }

    /// Calculée : un `static let` fige sa chaîne dans la langue du premier accès.
    private static var sdkMissing: AuthFailure {
        AuthFailure.form(String(localized: "SDK Firebase manquant dans la cible iOS.", bundle: .app))
    }

    /// Les seuls codes Firebase qu'on rencontre réellement sur ce parcours.
    ///
    /// Le reste tombe dans un message générique volontairement court : allonger
    /// la liste pour couvrir des cas qui n'arrivent pas revient à maintenir du
    /// texte que personne ne lira jamais.
    private static func translate(_ error: Error, during operation: Operation) -> AuthFailure {
#if canImport(FirebaseAuth)
        let code = (error as NSError).code

        switch code {
        case AuthErrorCode.invalidEmail.rawValue:
            return AuthFailure(field: .email, message: String(localized: "Cette adresse n'est pas valide.", bundle: .app))

        case AuthErrorCode.emailAlreadyInUse.rawValue where operation == .link,
             AuthErrorCode.accountExistsWithDifferentCredential.rawValue where operation == .link:
            // Google sur une adresse déjà inscrite par mot de passe : ce
            // compte-là ne se retrouve qu'avec son mot de passe. La feuille
            // propose d'y entrer (`existingEmail`).
            return AuthFailure(
                field: .form,
                message: String(localized: "Un compte Cinechill existe déjà avec cette adresse email.", bundle: .app),
                existingEmail: (error as NSError).userInfo[AuthErrors.userInfoEmailKey] as? String ?? ""
            )

        case AuthErrorCode.emailAlreadyInUse.rawValue:
            return AuthFailure(
                field: .email,
                message: String(localized: "Un compte existe déjà pour cette adresse.", bundle: .app),
                repair: .signIn
            )

        case AuthErrorCode.accountExistsWithDifferentCredential.rawValue,
             AuthErrorCode.credentialAlreadyInUse.rawValue:
            // Apple ou Google sur une adresse déjà inscrite par mot de passe :
            // Firebase n'accepte qu'un compte par adresse. « Réessayer » ne
            // mènerait nulle part, c'est le mot de passe qu'il faut.
            return AuthFailure(
                field: .email,
                message: String(localized: "Un compte existe déjà avec cette adresse. Connecte-toi avec ton mot de passe.", bundle: .app),
                repair: .signIn
            )

        case AuthErrorCode.userNotFound.rawValue:
            // Plus de « Créer un compte » à proposer : sans compte, on se sert
            // de l'app depuis l'accueil. Ce code ne remonte d'ailleurs que si
            // la protection contre l'énumération est désactivée en console.
            return AuthFailure(
                field: .email,
                message: String(localized: "Aucun compte pour cette adresse.", bundle: .app)
            )

        case AuthErrorCode.wrongPassword.rawValue,
             AuthErrorCode.invalidCredential.rawValue:
            // Firebase ne distingue plus « mauvais mot de passe » de « compte
            // inconnu » : la phrase ne doit donc pas prétendre le contraire.
            return AuthFailure(
                field: .password,
                message: String(localized: "Email ou mot de passe incorrect.", bundle: .app),
                repair: .resetPassword
            )

        case AuthErrorCode.weakPassword.rawValue:
            return AuthFailure(field: .password, message: String(localized: "8 caractères au minimum.", bundle: .app))

        case AuthErrorCode.expiredActionCode.rawValue,
             AuthErrorCode.invalidActionCode.rawValue:
            return AuthFailure(field: .form, message: String(localized: "Ce lien a expiré ou a déjà servi.", bundle: .app))

        case AuthErrorCode.userDisabled.rawValue:
            return AuthFailure(field: .form, message: String(localized: "Ce compte est désactivé.", bundle: .app))

        case AuthErrorCode.tooManyRequests.rawValue:
            return AuthFailure(
                field: .form,
                message: String(localized: "Trop de tentatives. Réessaie dans quelques minutes.", bundle: .app)
            )

        case AuthErrorCode.networkError.rawValue:
            // Ce qu'on peut vérifier soi-même, et le bouton « Réessayer » à côté.
            return AuthFailure(
                field: .form,
                message: String(localized: "On n'arrive pas à joindre le serveur. Vérifie ta connexion internet.", bundle: .app),
                isRetryable: true
            )

        default:
            // Une panne qu'on ne sait pas nommer ne doit pas accuser le réseau :
            // c'est ce faux diagnostic qui avait fait chercher une panne réseau
            // inexistante (voir `signInWithApple`).
            return AuthFailure(
                field: .form,
                message: String(localized: "Ça n'a pas marché. Réessaie dans un instant.", bundle: .app),
                isRetryable: true
            )
        }
#else
        return sdkMissing
#endif
    }

    /// Une seule porte de sortie pour les erreurs : elle publie le message et
    /// renvoie la panne, si bien qu'aucun appelant ne peut oublier l'un des deux.
    @discardableResult
    private func fail(_ failure: AuthFailure) -> AuthFailure {
        errorMessage = failure.message
        return failure
    }

    // MARK: - Saisie

    static func normalize(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Vérification volontairement grossière : le seul juge de la validité d'une
    /// adresse est le serveur qui lui envoie un message. Refuser ici ne sert qu'à
    /// éviter un aller-retour sur une faute évidente.
    static func isPlausibleEmail(_ address: String) -> Bool {
        guard let at = address.firstIndex(of: "@"), at != address.startIndex else { return false }
        let domain = address[address.index(after: at)...]
        return !domain.isEmpty
            && domain.contains(".")
            && !domain.hasPrefix(".")
            && !domain.hasSuffix(".")
            && !address.contains(" ")
            && address.filter { $0 == "@" }.count == 1
    }

    private static var rootViewController: UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController
    }
}
