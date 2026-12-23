//
//  RootView.swift
//  Cinechill_iOS
//

import SwiftUI
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

/// L'aiguillage de l'app : l'ouverture, puis l'accueil sans compte ou les onglets.
///
/// Cette vue existe pour une raison que le fichier `App` ne pouvait pas remplir : elle vit
/// **pendant** l'ouverture. `MainTabView` n'est construite qu'une fois le splash terminé, si
/// bien que tout ce que l'accueil demande au réseau ne partait qu'à ce moment-là. Toute
/// l'ouverture s'écoulait sans qu'aucune donnée ne soit en vol.
///
/// L'accueil est donc préchargé ici, dès que l'auth a répondu, et son modèle est prêté à
/// `MainTabView` plutôt que créé par elle. Les deux appels au chargement se croisent sans se
/// gêner : `loadAllIfNeeded` ne fait rien si le préchargement est déjà passé, et l'écran
/// affiche son attente normale s'il est encore en vol.
///
/// Le périmètre est volontairement l'accueil seul. Les quatre autres onglets ne sont pas montés
/// à l'ouverture, et les précharger reviendrait à lancer cinq écrans de requêtes pour un
/// utilisateur qui en regardera un.
struct RootView: View {
    @EnvironmentObject private var authService: AuthService
    @EnvironmentObject private var libraryStore: LibraryStore
    @EnvironmentObject private var profileStore: UserProfileStore

    /// Le répertoire et l'accueil sont tenus ici plutôt que dans `MainTabView` : c'est ce qui
    /// leur permet d'exister, et donc de charger, avant que le moindre onglet ne soit monté.
    @State private var catalog = MediaCatalog()
    @State private var homeModel: HomeViewModel
    /// Le pays des plateformes. Il change dans « Mes plateformes », ou avec le
    /// compte App Store.
    @State private var region = WatchRegionStore.shared

    /// Vit dans le fichier `App` pour survivre au changement de langue, qui rebâtit cette vue.
    @Binding var splashFinished: Bool

    /// Le code d'action d'un lien « mot de passe oublié ». L'app est seule à
    /// voir passer les URL entrantes ; elle le transmet à l'écran, qui le
    /// consomme puis le rend.
    @State private var passwordResetCode: String?

    init(splashFinished: Binding<Bool>) {
        _splashFinished = splashFinished
        let client = BackendPopularClient()
        _homeModel = State(initialValue: HomeViewModel(
            repository: PopularRepository(client: client),
            metadataClient: client
        ))
    }

    var body: some View {
        Group {
            if !splashFinished || authService.isInitializing {
                SplashView { splashFinished = true }
                    .transition(.opacity)
            } else if authService.isAuthenticated {
                // Rebâtis quand le compte change, après la réunion de deux
                // galeries : le deck, la Porte et les badges en mémoire sont
                // ceux du compte d'avant.
                MainTabView(catalog: catalog, homeModel: homeModel)
                    .id(authService.currentUID)
                    .transition(.opacity)
            } else {
                // Pas de session : l'accueil, et « C'est parti » crée le
                // compte du téléphone. Plus d'écran d'inscription.
                FirstLaunchView(
                    resetCode: passwordResetCode,
                    onResetCodeConsumed: { passwordResetCode = nil }
                )
                .transition(.opacity)
            }
        }
        // Le lien de réinitialisation ramène dans l'app plutôt que sur la
        // page web de Firebase — à condition qu'une URL d'action
        // personnalisée soit déclarée en console et le domaine associé dans
        // les entitlements. Sans cette configuration, ce bloc n'est jamais
        // atteint et le parcours s'arrête à l'écran « lien envoyé ».
        .onOpenURL { url in
            if let code = AuthService.passwordResetCode(from: url) {
                passwordResetCode = code
                splashFinished = true
                return
            }
#if canImport(GoogleSignIn)
            // Le retour de la feuille Google, quand elle passe par Safari.
            _ = GIDSignIn.sharedInstance.handle(url)
#endif
        }
        // Le même Prime Video ne porte pas le même identifiant partout : la
        // bibliothèque lit la sélection avec les plateformes du pays.
        .onChange(of: catalog.platforms, initial: true) { _, platforms in
            libraryStore.usePlatforms(platforms)
        }
        .onChange(of: region.current) { _, _ in
            Task { await catalog.loadIfNeeded() }
        }
        .animation(.easeOut(duration: 0.25), value: splashFinished)
        .animation(.easeOut(duration: 0.25), value: authService.isInitializing)
        // Par compte, et pas seulement à la connexion : sans ça, le compte
        // suivant sur le même téléphone voyait l'accueil personnalisé du
        // précédent, « parce que tu as vu » compris.
        .task(id: authService.currentUID) {
            // Le nom et la photo de l'en-tête suivent le compte : sans ça, le
            // suivant voyait la photo du précédent tant qu'il n'ouvrait pas son
            // profil.
            profileStore.refresh()
            Task { await profileStore.publishAvatarIfNeeded() }
            // La clé qui retrouvera ce compte sur un autre iPhone, et le
            // téléphone rattaché au compte pour les notifications : après la
            // réunion de deux galeries, le compte n'est plus le même.
            Task { await SessionRestore.ensureKey() }
            Task { await PushRegistration.shared.sync() }
            await preloadHome()
        }
    }

    /// Remplit l'accueil pendant que l'ouverture se joue.
    ///
    /// L'ordre compte. Le répertoire des genres et des plateformes part tout de suite : il ne
    /// dépend de personne, et une bonne moitié de l'app l'attend. « Populaire » attend les
    /// plateformes déclarées, sans quoi il serait chargé sans filtre puis rechargé
    /// avec — deux fois le même aller-retour, et une liste qui change sous les yeux au moment
    /// précis où l'écran apparaît.
    private func preloadHome() async {
        guard authService.isAuthenticated else { return }
        await WatchRegionStore.shared.waitForFirstAnswer()

        async let repertoire: Void = catalog.loadIfNeeded()

        // Seul « populaire » attend les plateformes déclarées ; les rangées et
        // le répertoire partent tout de suite.
        homeModel.prepare(forAccount: authService.currentUID)
        await homeModel.loadAllIfNeeded(awaitingPlatforms: {
            await libraryStore.waitForPreferences(upTo: .seconds(2))
            return libraryStore.preferredPlatformIDs
        })
        await repertoire
    }
}
