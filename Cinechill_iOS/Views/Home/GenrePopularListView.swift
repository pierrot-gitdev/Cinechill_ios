import SwiftUI

/// Un genre, ouvert en grille — « Le Rayon ».
///
/// C'est l'écran qui n'avait jamais été repris : `ProgressView`, deux
/// `ContentUnavailableView`, une carte à pastilles vertes et bleues qu'aucun
/// autre écran n'employait, et `AsyncImage` qui contournait le cache d'affiches.
///
/// Trois décisions le remettent dans l'application :
///
/// - **Trois colonnes, pas deux.** Neuf affiches par écran au lieu de quatre.
///   Sur un écran de balayage, la densité *est* la fonction : c'est le nombre de
///   titres qu'on écarte d'un coup d'œil qui décide de son utilité.
/// - **Le filtre des plateformes descend dans le contenu**, avec les logos
///   actifs visibles. On sait ce qu'on filtre sans ouvrir de feuille — et la
///   feuille qui doublonnait les réglages a pu disparaître.
/// - **`PosterCell` remplace `ContentCardView`.** Un composant retiré vaut mieux
///   qu'un composant repeint.
struct GenrePopularListView: View {
    let category: HomeBrowseCategory
    let homeModel: HomeViewModel

    @EnvironmentObject private var libraryStore: LibraryStore
    @Environment(MediaCatalog.self) private var catalog

    @State private var items: [MediaItem] = []
    /// Vrai d'entrée : sinon l'état vide « Rien dans ce genre »
    /// clignote une image avant que le chargement ne parte.
    @State private var loading = true
    /// « Voir sans filtre » ne vaut que pour cet écran : effacer les
    /// plateformes de l'utilisateur pour toute l'app depuis un état vide
    /// défaisait un réglage pris ailleurs, sans prévenir.
    @State private var ignoresPlatforms = false
    /// Les plateformes de la dernière requête, pour ne recharger que si elles changent.
    @State private var loadedPlatformIDs: Set<String>?
    /// Le réglage des plateformes vu au dernier passage. Les `task` repartent à
    /// chaque retour depuis une fiche : sans lui, un retour défaisait « Voir
    /// sans filtre » alors que rien n'avait changé.
    @State private var seenPlatformSetting: Set<String>?
    @State private var errorMessage: String?
    @State private var showPlatforms = false

    @Environment(\.horizontalSizeClass) private var widthClass
    private var columns: [GridItem] { GridItem.posters(widthClass) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                platformRow

                // Un rechargement garde la grille : la position de défilement
                // et les affiches restent là pendant qu'il passe.
                if loading && items.isEmpty {
                    loadingState
                } else if errorMessage != nil {
                    // La conséquence et non la cause : le message du serveur
                    // (« HTTP 503 ») ne disait rien à personne.
                    PlanEmptyState(
                        icon: .salle,
                        title: String(localized: "Chargement impossible", bundle: .app),
                        message: String(localized: "On n'a pas pu charger les films de ce genre. Vérifie ta connexion.", bundle: .app),
                        actionTitle: String(localized: "Réessayer", bundle: .app),
                        action: { Task { await load() } }
                    )
                    .padding(.top, 60)
                } else if items.isEmpty {
                    PlanEmptyState(
                        icon: .chercher,
                        title: String(localized: "Rien dans ce genre", bundle: .app),
                        message: emptyMessage,
                        actionTitle: hasPlatformFilter ? String(localized: "Voir sans filtre", bundle: .app) : nil,
                        action: hasPlatformFilter ? { showWithoutFilter() } : nil
                    )
                    .padding(.top, 60)
                } else {
                    grid
                }
            }
            .padding(.bottom, 28)
            .foldsTabBar()
        }
        .background { PlanGround().ignoresSafeArea() }
        .safeAreaInset(edge: .top) {
            PlanHeader(category.title) {
                if !items.isEmpty {
                    PlanHeaderCount(value: items.count.formatted())
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showPlatforms) {
            PlatformPickerSheet()
                .environmentObject(libraryStore)
                .environment(catalog)
        }
        // Une seule fois : la `task` repart à chaque retour depuis une fiche,
        // et rechargeait la grille en perdant la position.
        .task(id: category.id) {
            guard loadedPlatformIDs == nil else { return }
            await load()
        }
        .task(id: libraryStore.preferredPlatformIDs) {
            let setting = libraryStore.preferredPlatformIDs
            let previous = seenPlatformSetting
            seenPlatformSetting = setting
            guard let previous, previous != setting else { return }
            // Un réglage changé reprend la main sur « Voir sans filtre ».
            ignoresPlatforms = false
            // Les plateformes se cochent une à une : on attend la dernière.
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled,
                  let loadedPlatformIDs, loadedPlatformIDs != effectivePlatformIDs else { return }
            await load()
        }
    }

    // MARK: - Le filtre, en ligne

    /// Une ligne, pas une feuille : on voit ce qu'on filtre sans rien ouvrir, et
    /// le réglage reste celui des réglages — un seul, à un seul endroit.
    private var platformRow: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Text(selectedPlatforms.isEmpty
                     ? String(localized: "Toutes plateformes", bundle: .app)
                     : String(localized: "Mes plateformes", bundle: .app))
                    .planLabel()
                    .foregroundStyle(Ink.ink2)

                if !selectedPlatforms.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(selectedPlatforms.prefix(4)) { platform in
                            platformLogo(platform)
                        }
                        if selectedPlatforms.count > 4 {
                            Text(verbatim: "+\(selectedPlatforms.count - 4)")
                                .planFont(10)
                                .monospacedDigit()
                                .foregroundStyle(Ink.ink2)
                        }
                    }
                }

                Spacer(minLength: 8)

                Button {
                    showPlatforms = true
                } label: {
                    Text("Modifier", bundle: .app)
                        .planFont(12)
                        .foregroundStyle(Ink.ink2)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                        }
                        .frame(minHeight: 44)
                        .padding(.horizontal, 8)
                        .contentShape(Rectangle())
                        .padding(.horizontal, -8)
                }
                .buttonStyle(PressableScaleStyle())
                .accessibilityLabel(String(localized: "Modifier mes plateformes", bundle: .app))
            }
            .frame(minHeight: 44)
            .padding(.horizontal, Metrics.margin)

            PlanEdge().padding(.horizontal, Metrics.margin)
        }
    }

    /// Après « Voir sans filtre », la ligne dit « Toutes plateformes » : elle
    /// affichait encore les logos d'un filtre que la liste ne posait plus.
    private var selectedPlatforms: [StreamingPlatform] {
        catalog.platforms.filter { effectivePlatformIDs.contains($0.id) }
    }

    private var effectivePlatformIDs: Set<String> {
        ignoresPlatforms ? [] : libraryStore.preferredPlatformIDs
    }

    private var hasPlatformFilter: Bool {
        !effectivePlatformIDs.isEmpty
    }

    private func showWithoutFilter() {
        ignoresPlatforms = true
        Task { await load() }
    }

    private func platformLogo(_ platform: StreamingPlatform) -> some View {
        Group {
            if let url = platform.logoURL {
                PosterImageView(url: url)
            } else {
                Text(platform.shortLabel.prefix(2))
                    .planFont(8, weight: .semibold)
                    .foregroundStyle(Ink.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Ink.ground3)
            }
        }
        .frame(width: 20, height: 20)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Ink.rule, lineWidth: 1)
        )
        .accessibilityLabel(platform.name)
    }

    // MARK: - La grille

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(items) { item in
                NavigationLink(value: item) {
                    PosterCell(
                        posterPath: item.posterPath,
                        title: item.title,
                        inGallery: libraryStore.isInGallery(item),
                        inWatchlist: libraryStore.isInWatchlist(item)
                    )
                }
                .buttonStyle(PressableScaleStyle(scale: 0.95))
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 18)
    }

    private var loadingState: some View {
        VStack(spacing: 14) {
            CinechillSpinner(size: 30)
            Text("Chargement…", bundle: .app)
                .planFont(12.5)
                .foregroundStyle(Ink.ink3)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 90)
    }

    private var emptyMessage: String {
        hasPlatformFilter
            ? String(localized: "Aucun film de ce genre sur tes plateformes en ce moment.", bundle: .app)
            : String(localized: "Essaie un autre genre.", bundle: .app)
    }

    private func load() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let platformIDs = effectivePlatformIDs
            items = try await homeModel.loadTopForCategory(category, platformIDs: platformIDs)
            loadedPlatformIDs = platformIDs
        } catch {
            if error is CancellationError { return }
            // Le texte affiché est fixe ; on garde la cause pour le débogage.
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            items = []
        }
    }
}
