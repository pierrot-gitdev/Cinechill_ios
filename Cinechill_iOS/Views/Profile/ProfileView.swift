import SwiftUI

/// Le profil, construit autour de l'écu : la distinction et le badge choisi.
///
/// L'écran reste volontairement quasi monochrome. S'il a sa propre identité
/// chromatique, le badge la sienne et la distinction la sienne, les trois se
/// battent ; en laissant la surface sobre, changer de badge ou monter d'une
/// distinction change réellement l'allure du profil, ce qui est tout l'intérêt
/// des deux.
///
/// Les badges gardent leur rangée de vignettes sous les compteurs : le badge en
/// vitrine se voit en grand dans l'écu, les autres se parcourent en images. Une
/// liste de noms datés avait été essayée à cette place et rendait la collection
/// abstraite — un badge se reconnaît à son dessin avant son nom.
struct ProfileView: View {
    @Bindable var badgesModel: BadgesViewModel

    @EnvironmentObject private var profileStore: UserProfileStore
    @EnvironmentObject private var libraryStore: LibraryStore
    @EnvironmentObject private var socialStore: SocialStore
    @Environment(MediaCatalog.self) private var catalog
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @Environment(\.horizontalSizeClass) private var widthClass

    @State private var showHandleSheet = false
    @State private var showWatchTimeShare = false

    /// Le même total que la galerie et que le profil public : les films, et une
    /// fois chaque série. Seule la distinction, juste au-dessus, ne compte que
    /// des films : c'est un palier de la Porte.
    private var galleryCount: Int { libraryStore.seenTitleCount }

    var body: some View {
        NavigationStack {
            ScrollView {
                SideBySide(
                    asideShare: 0.36, asideOnTrailing: false,
                    stackSpacing: 30, columnSpacing: 44, isEnabled: widthClass.isWide
                ) {
                    VStack(alignment: .leading, spacing: 30) {
                        signatureCard
                        watchTimeBlock
                        hallRow
                    }
                    VStack(alignment: .leading, spacing: 30) {
                        MyTopFilmsSection()
                        HallOfFameSection()
                        badgesSection
                        dnaSection
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .wideColumn(Wide.page)
                .padding(.top, 22)
                .padding(.bottom, 36)
            }
            // Le fond passe sous l'en-tête : posé sans `ignoresSafeArea`, il
            // s'arrêtait au bas du plafond, et le fondu du voile laissait voir
            // le noir du plein écran, une bande sombre entre les deux.
            .background { PlanGround().ignoresSafeArea() }
            .navigationBarHidden(true)
            .safeAreaInset(edge: .top) { topBar }
            .navigationDestination(for: MediaItem.self) { item in
                ItemDetailView(item: item)
            }
            .navigationDestination(for: HallRoute.self) { route in
                switch route {
                case .following:
                    FollowListView(mode: .following)
                case .followers:
                    FollowListView(mode: .followers)
                case .search:
                    SearchView(scope: .profiles)
                }
            }
        }
        .sheet(isPresented: $showHandleSheet) {
            ClaimHandleSheet()
                .environmentObject(socialStore)
        }
        .libraryToasts()
        .sheet(isPresented: $showWatchTimeShare) {
            WatchTimeShareSheet(watch: libraryStore.watchTime)
        }
        .task {
            profileStore.refresh()
            await catalog.loadIfNeeded()
            await badgesModel.refreshIfNeeded(libraryStore.badgeFacts)
            // Rattrape les profils publics créés avant que le nom affiché ne
            // soit synchronisé avec les réglages — sans ça, un profil déjà
            // existant resterait cherchable par pseudo seulement.
            // Le nom choisi seulement : jamais le repli tiré de l'adresse e-mail.
            if let name = profileStore.chosenName {
                await socialStore.syncDisplayName(name)
            }
        }
    }

    // MARK: - Barre

    /// Le plafond commun, avec ses deux actions. L'écran avait sa propre barre
    /// translucide, quatrième plafond de l'application pour un seul volume.
    private var topBar: some View {
        PlanHeader(String(localized: "Profil", bundle: .app), leading: .back) {
            HStack(spacing: 0) {
                // La recherche de profils n'a pas de place permanente dans la
                // navigation : on la trouve là où l'on gère ses relations.
                NavigationLink(value: HallRoute.search) {
                    CinechillHallIconView(.chercher)
                        .frame(width: 18, height: 18)
                        .foregroundStyle(Ink.ink2)
                        // 44 pt : la cible d'un doigt, pas celle du dessin.
                        .frame(width: Metrics.control, height: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.9))
                .accessibilityLabel(String(localized: "Rechercher un profil", bundle: .app))

                // Poussés et non présentés en feuille : les réglages ont leurs
                // propres écrans (notifications, comptes bloqués), et une
                // feuille de la hauteur de l'écran posée sur un plein écran
                // laissait deux croix l'une au-dessus de l'autre.
                NavigationLink {
                    SettingsView()
                } label: {
                    SettingsGearGlyph()
                        .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Ink.ink2)
                        .frame(width: 19, height: 19)
                        .frame(width: Metrics.control, height: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableScaleStyle(scale: 0.9))
                .accessibilityLabel(String(localized: "Réglages", bundle: .app))
            }
        }
    }

    // MARK: - La carte

    private var signatureCard: some View {
        ProfileSignatureCard()
    }

    // MARK: - Temps passé devant l'écran

    private var watchTimeBlock: some View {
        let watch = libraryStore.watchTime
        return WatchTimeBlock(
            watch: watch,
            isLoading: !libraryStore.hasLoadedGalleryOnce,
            onShare: watch.totalMinutes > 0 ? { showWatchTimeShare = true } : nil
        )
    }

    // MARK: - Le Hall

    /// Les deux compteurs du Hall, posés juste sous la carte de signature.
    /// Une seule ligne neuve sur tout l'écran : abonnés et abonnements sont
    /// une propriété du profil, pas une destination de la navigation.
    @ViewBuilder
    private var hallRow: some View {
        if socialStore.myProfile == nil, socialStore.hasLoadedProfileOnce {
            claimHandleBanner
        } else {
            // Cinq compteurs sur deux cartes séparées disaient la même chose de
            // deux façons. Une seule rangée, entre deux filets : les chiffres du
            // profil sont une propriété du profil, pas cinq objets posés dessus.
            VStack(spacing: 0) {
                PlanEdge()
                // Aux tailles d'accessibilité, deux rangées de deux : sur une
                // seule, « Abonnements » ne tenait plus qu'en se rétrécissant.
                if typeSize.isAccessibilitySize || widthClass.isWide {
                    HStack(spacing: 0) { followingCell; followersCell }
                    HStack(spacing: 0) { seenCell; toWatchCell }
                } else {
                    HStack(spacing: 0) { followingCell; followersCell; seenCell; toWatchCell }
                }
                PlanEdge()
            }
        }
    }

    private var followingCell: some View {
        statCell(value: socialStore.myProfile?.followingCount ?? 0, label: String(localized: "Abonnements", bundle: .app), route: .following)
    }

    private var followersCell: some View {
        statCell(value: socialStore.myProfile?.followerCount ?? 0, label: String(localized: "Abonnés", bundle: .app), route: .followers)
    }

    private var seenCell: some View {
        statCell(value: galleryCount, label: String(localized: "Vus", bundle: .app))
    }

    private var toWatchCell: some View {
        statCell(value: libraryStore.watchlistItems.count, label: String(localized: "À voir", bundle: .app))
    }

    private func statCell(value: Int, label: String, route: HallRoute? = nil) -> some View {
        let content = VStack(spacing: 5) {
            Text(verbatim: value.formatted(.number.locale(AppLanguage.current.locale)))
                .planTitle(21)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(Ink.ink)
            Text(label)
                .planLabel()
                .foregroundStyle(Ink.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .contentShape(Rectangle())

        return Group {
            if let route {
                NavigationLink(value: route) { content }
                    .buttonStyle(PressableScaleStyle(scale: 0.97))
            } else {
                content
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(value.formatted(.number.locale(AppLanguage.current.locale))) \(label)"))
    }

    /// Sans pseudo, on n'est ni trouvable ni suivable : l'invitation remplace
    /// donc les compteurs plutôt que de les afficher vides.
    private var claimHandleBanner: some View {
        Button {
            showHandleSheet = true
        } label: {
            HStack(alignment: .top, spacing: 11) {
                PlanLight().padding(.top, 6)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Choisis ton pseudo", bundle: .app)
                        .planFont(13, weight: .medium)
                        .foregroundStyle(Ink.ink)
                    Text("Pour qu'on puisse te retrouver et te recommander des films.", bundle: .app)
                        .planFont(11.5)
                        .foregroundStyle(Ink.ink2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
            .overlay(alignment: .top) { PlanEdge() }
            .overlay(alignment: .bottom) { PlanEdge() }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Badges

    private var badgesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Mes badges", bundle: .app)
                    .planTitle(21)
                    .foregroundStyle(Ink.ink)
                Spacer()
                NavigationLink(destination: BadgeGalleryView(model: badgesModel)) {
                    HStack(spacing: 7) {
                        Text(verbatim: "\(badgesModel.unlockedCount)")
                            .planLabel()
                            .monospacedDigit()
                            .foregroundStyle(Ink.ink2)
                        Text("Tout voir", bundle: .app)
                            .planFont(12)
                            .foregroundStyle(Ink.ink2)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Ink.ruleSet).frame(height: 1).offset(y: 2)
                            }
                    }
                    // 44 pt de cible autour d'un lien de 15 pt.
                    .contentShape(Rectangle().inset(by: -15))
                }
                .buttonStyle(.plain)
            }

            // « Tu gagnes le premier avec ton premier film » ne se dit qu'à
            // qui n'a pas de badge pour de bon : pas pendant le chargement,
            // ni quand le serveur n'a pas répondu à quelqu'un qui a des films.
            if badgesModel.showcase.isEmpty {
                if badgesModel.hasProgress || galleryCount == 0 {
                    emptyBadges
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(badgesModel.showcase) { badge in
                            BadgeView(badge: badge, isUnlocked: true, size: 62)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 6)
                }
                .scrollClipDisabled()
            }
        }
    }

    private var emptyBadges: some View {
        NavigationLink(destination: BadgeGalleryView(model: badgesModel)) {
            HStack(spacing: 14) {
                if let first = BadgeCatalog.all.first {
                    BadgeView(badge: first, isUnlocked: false, size: 52)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Quinze badges à décrocher", bundle: .app)
                        .planFont(13, weight: .medium)
                        .foregroundStyle(Ink.ink)
                    Text("Tu gagnes le premier avec ton premier film.", bundle: .app)
                        .planFont(11.5)
                        .foregroundStyle(Ink.ink2)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
            .overlay(alignment: .top) { PlanEdge() }
            .overlay(alignment: .bottom) { PlanEdge() }
        }
        .buttonStyle(.plain)
    }

    // MARK: - ADN

    @ViewBuilder
    private var dnaSection: some View {
        let shares = genreShares
        if !shares.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Tes goûts", bundle: .app)
                    .planTitle(21)
                    .foregroundStyle(Ink.ink)

                GeometryReader { proxy in
                    HStack(spacing: 1.5) {
                        ForEach(shares) { share in
                            Rectangle()
                                .fill(share.color)
                                .frame(width: max(2, proxy.size.width * share.share - 1.5))
                        }
                    }
                }
                .frame(height: 6)

                FlowLayout(spacing: 14) {
                    ForEach(shares.prefix(4)) { share in
                        HStack(spacing: 6) {
                            Rectangle().fill(share.color).frame(width: 5, height: 5)
                            Text(share.name).foregroundStyle(Ink.ink2)
                            Text(share.percentText).foregroundStyle(Ink.ink).monospacedDigit()
                        }
                        .planFont(11)
                    }
                }
            }
        }
    }

    /// Réutilise la même barre proportionnelle que la galerie plutôt que
    /// d'inventer un second langage visuel pour la même information.
    private var genreShares: [GenreShare] {
        var counts: [Int: Int] = [:]
        for entry in libraryStore.galleryItems {
            guard let genreID = entry.genreIds.first(where: { catalog.genreNames[$0] != nil })
                ?? entry.genreIds.first else { continue }
            counts[genreID, default: 0] += 1
        }
        let total = Double(counts.values.reduce(0, +))
        guard total > 0 else { return [] }

        let ranked = counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
        var shares = ranked.prefix(5).enumerated().map { index, pair in
            GenreShare(
                id: pair.key,
                name: catalog.genreNames[pair.key] ?? String(localized: "Genre \(pair.key)", bundle: .app),
                share: Double(pair.value) / total,
                colorIndex: index
            )
        }
        let remainder = ranked.dropFirst(5).map(\.value).reduce(0, +)
        if remainder > 0 {
            shares.append(GenreShare(id: -1, name: String(localized: "Autres", bundle: .app), share: Double(remainder) / total, colorIndex: -1))
        }
        return shares
    }
}

/// La molette des réglages, au trait : huit dents et le moyeu, sur la grille
/// de 24 des autres glyphes. La forme que tout le monde lit « réglages » sans
/// réfléchir ; les glissières qu'elle remplace demandaient un temps de
/// lecture (retour de Pierre, 19 oct. 2026).
private struct SettingsGearGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        let center = CGPoint(x: rect.midX, y: rect.midY)
        func point(_ radius: CGFloat, _ degrees: Double) -> CGPoint {
            let angle = degrees * .pi / 180
            return CGPoint(
                x: center.x + radius * scale * CGFloat(cos(angle)),
                y: center.y + radius * scale * CGFloat(sin(angle))
            )
        }

        let teeth = 8
        let outer: CGFloat = 9.4
        let root: CGFloat = 7.0
        let step = 360.0 / Double(teeth)

        var path = Path()
        for index in 0 ..< teeth {
            let middle = -90 + Double(index) * step
            if index == 0 {
                path.move(to: point(root, middle - 14))
            }
            path.addLine(to: point(outer, middle - 8.5))
            path.addLine(to: point(outer, middle + 8.5))
            path.addLine(to: point(root, middle + 14))
            path.addArc(
                center: center, radius: root * scale,
                startAngle: .degrees(middle + 14),
                endAngle: .degrees(middle + step - 14),
                clockwise: false
            )
        }
        path.closeSubpath()
        path.addEllipse(in: CGRect(
            x: center.x - 3 * scale, y: center.y - 3 * scale,
            width: 6 * scale, height: 6 * scale
        ))
        return path
    }
}
