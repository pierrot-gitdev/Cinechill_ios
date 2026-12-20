//
//  PosterImageCache.swift
//  Cinechill_iOS
//

import SwiftUI
import UIKit

/// Cache mémoire d'affiches, avec préchargement.
///
/// `AsyncImage` ne sait pas précharger : chaque carte du deck partirait en
/// chargement au moment où elle devient visible, donc juste après un swipe —
/// exactement le moment où la fluidité compte le plus. Ici les affiches des
/// cartes suivantes sont téléchargées et décodées à l'avance, et la vue les
/// récupère de façon synchrone, sans une frame de placeholder.
final class PosterImageCache: @unchecked Sendable {
    static let shared = PosterImageCache()

    /// `NSCache` est thread-safe par contrat Apple. Les téléchargements en
    /// cours, eux, vivent dans un acteur : verrouiller à cheval sur un point de
    /// suspension `await` n'est pas permis en mode strict Swift 6.
    private let cache = NSCache<NSURL, UIImage>()
    private let downloads = PosterDownloads()

    private init() {
        cache.countLimit = 120
    }

    /// Affiche déjà en cache, ou `nil`. Synchrone : c'est ce qui permet
    /// d'afficher la carte suivante sans transition.
    func cached(_ url: URL?) -> UIImage? {
        guard let url else { return nil }
        return cache.object(forKey: url as NSURL)
    }

    /// Pose une affiche déjà en main (embarquée dans l'app) : l'écran qui la
    /// demandera la trouvera sans réseau.
    func seed(_ image: UIImage, for url: URL) {
        cache.setObject(image, forKey: url as NSURL)
    }

    /// L'affiche, téléchargée une seule fois quel que soit le nombre de
    /// demandeurs.
    ///
    /// Le préchargement du deck et la carte demandaient la même affiche presque
    /// au même instant, et chacun la téléchargeait : sur une connexion lente,
    /// l'affiche du dessus partageait le débit avec sa propre copie. Chaque
    /// demandeur se joint maintenant au téléchargement déjà en cours.
    ///
    /// Un demandeur annulé (la vue est partie, son onglet est caché) se retire ;
    /// quand plus personne n'attend l'affiche, son téléchargement s'arrête et
    /// laisse le débit à l'écran qu'on regarde.
    func image(for url: URL) async -> UIImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard !Task.isCancelled else { return nil }

        let waiter = UUID()
        let downloads = downloads
        let download = await downloads.join(url, as: waiter)
        let image = await withTaskCancellationHandler {
            await download.value
        } onCancel: {
            Task { await downloads.leave(url, waiter: waiter) }
        }
        // En cache avant de se retirer : le suivant qui demande l'affiche la
        // trouve là, sans relancer de téléchargement.
        if let image { cache.setObject(image, forKey: url as NSURL) }
        await downloads.leave(url, waiter: waiter)
        return image
    }

    /// Précharge en tâche de fond, toutes les affiches à la fois. Pour les
    /// grilles, où aucune ne passe avant les autres.
    func prefetch(_ urls: [URL?]) {
        for url in missing(urls) {
            Task(priority: .utility) {
                _ = await self.image(for: url)
            }
        }
    }

    /// Précharge la première affiche seule, puis les suivantes ensemble.
    ///
    /// C'est l'ordre du deck : la carte du dessus est la seule qu'on regarde.
    /// Lancées ensemble, ses cinq affiches se partageaient la connexion, et sur
    /// un débit faible celle du dessus arrivait cinq fois plus tard.
    func prefetchFirstAlone(_ urls: [URL?]) {
        let pending = missing(urls)
        guard let first = pending.first else { return }
        let rest = pending.dropFirst()

        Task(priority: .utility) {
            _ = await self.image(for: first)
            await withDiscardingTaskGroup { group in
                for url in rest {
                    group.addTask { _ = await self.image(for: url) }
                }
            }
        }
    }

    /// Les URLs pas encore en cache, sans doublon, dans l'ordre donné.
    private func missing(_ urls: [URL?]) -> [URL] {
        var seen = Set<URL>()
        return urls.compactMap { url in
            guard let url,
                  cache.object(forKey: url as NSURL) == nil,
                  seen.insert(url).inserted else { return nil }
            return url
        }
    }
}

/// Les téléchargements d'affiches en cours, un par URL, avec ceux qui les
/// attendent.
private actor PosterDownloads {
    private struct Entry {
        let task: Task<UIImage?, Never>
        var waiters: Set<UUID>
    }

    private var entries: [URL: Entry] = [:]

    /// Le téléchargement de l'URL : celui en cours, ou un neuf.
    func join(_ url: URL, as waiter: UUID) -> Task<UIImage?, Never> {
        if var entry = entries[url] {
            entry.waiters.insert(waiter)
            entries[url] = entry
            return entry.task
        }
        let task = Task<UIImage?, Never> { await Self.fetch(url) }
        entries[url] = Entry(task: task, waiters: [waiter])
        return task
    }

    /// Se retirer deux fois est sans effet : l'annulation et la fin normale
    /// passent toutes les deux par ici.
    func leave(_ url: URL, waiter: UUID) {
        guard var entry = entries[url], entry.waiters.remove(waiter) != nil else { return }
        if entry.waiters.isEmpty {
            // Terminé, l'annulation ne fait rien ; en cours, elle coupe la
            // requête.
            entry.task.cancel()
            entries[url] = nil
        } else {
            entries[url] = entry
        }
    }

    /// Le délai d'attente est celui de `URLSession` : 60 secondes sans
    /// recevoir un octet. Une affiche lente finit par arriver.
    @concurrent
    private static func fetch(_ url: URL) async -> UIImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }
}

/// Affiche une image du `PosterImageCache`, en la prenant en cache dès l'init
/// pour éviter tout clignotement au changement de carte.
struct PosterImageView: View {
    private let url: URL?
    /// `fill` remplit le cadre et rogne le débord : c'est ce que veulent les
    /// grilles et les vignettes, dont la maille est réglée d'avance. `fit`
    /// montre l'affiche entière, à ses proportions, et laisse le fond paraître
    /// autour : c'est ce que veut une affiche qu'on regarde pour elle-même.
    private let contentMode: ContentMode
    /// Faux quand l'appelant dessine son propre repli sous l'affiche (le titre,
    /// les initiales) : il reste alors visible pendant le chargement, et pour
    /// de bon si l'affiche ne vient jamais (404).
    private let showsPlaceholder: Bool
    /// Une affiche à laisser passer avant celle-ci. Les cartes du dessous du
    /// deck attendent celle du dessus : chargées en même temps, elles lui
    /// prenaient les deux tiers du débit.
    private let waitsFor: URL?
    @State private var image: UIImage?
    /// L'URL de l'image affichée, pour savoir si elle vaut encore.
    @State private var shownURL: URL?
    /// Faux dans un onglet caché. Les onglets restent montés, à opacité
    /// nulle : sans ce garde, l'accueil continuait de télécharger ses affiches
    /// derrière « Découvrir » et retardait la carte qu'on regarde.
    @Environment(\.isSelectedTab) private var isSelectedTab

    init(
        url: URL?,
        contentMode: ContentMode = .fill,
        showsPlaceholder: Bool = true,
        waitsFor: URL? = nil
    ) {
        self.url = url
        self.contentMode = contentMode
        self.showsPlaceholder = showsPlaceholder
        self.waitsFor = waitsFor
        _image = State(initialValue: PosterImageCache.shared.cached(url))
        _shownURL = State(initialValue: url)
    }

    var body: some View {
        // `Color.clear` prend la taille proposée et la garde ; l'affiche remplit
        // par-dessus et le débord est rogné. Sans ce sas, `scaledToFill` fait
        // *grandir la vue* au-delà de ce qu'on lui propose : la pile qui la
        // contient se dimensionne sur l'image, le rognage arrive sur un cadre
        // déjà gonflé et ne retient rien. Une affiche portrait ne débordait que
        // de quelques points en hauteur, mais une couverture paysage traversait
        // l'écran par-dessus la mise en page.
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                } else if showsPlaceholder {
                    placeholder
                }
            }
            .clipped()
            .task(id: LoadKey(url: url, waitsFor: waitsFor, isWanted: isSelectedTab)) {
                // L'URL a changé sous la même vue (la salle de CinéMatch garde
                // son écran d'un film à l'autre) : l'image de l'ancienne ne
                // vaut plus. Sans ça, la première affiche restait à l'écran.
                if shownURL != url {
                    shownURL = url
                    image = PosterImageCache.shared.cached(url)
                } else if image == nil {
                    image = PosterImageCache.shared.cached(url)
                }
                // Onglet caché : la tâche précédente vient d'être annulée, et
                // son téléchargement avec si personne d'autre ne l'attend.
                // L'image déjà là reste à l'écran.
                guard image == nil, let url, isSelectedTab else { return }
                if let waitsFor, waitsFor != url {
                    _ = await PosterImageCache.shared.image(for: waitsFor)
                    guard !Task.isCancelled else { return }
                }
                let loaded = await PosterImageCache.shared.image(for: url)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }

    /// Ce qui relance le chargement quand il change.
    private struct LoadKey: Hashable {
        let url: URL?
        let waitsFor: URL?
        let isWanted: Bool
    }

    /// Le cadre vide, en attendant l'affiche. Un aplat de nuit et l'icône de la
    /// famille : `secondarySystemBackground` et `film` étaient deux des derniers
    /// emprunts au système dans une application par ailleurs entièrement
    /// dessinée — et sur une carte de « Découvrir », qui se lit en plein écran,
    /// le rectangle gris clair du système sautait aux yeux.
    ///
    /// L'icône se règle sur le cadre : à 30 pt fixes, elle était rognée dans
    /// une vignette de 24 pt ou un logo de plateforme de 20.
    private var placeholder: some View {
        GeometryReader { geo in
            let side = min(30, min(geo.size.width, geo.size.height) * 0.5)
            ZStack {
                Rectangle().fill(Ink.ground)
                CinechillHallIconView(.salle)
                    .frame(width: side, height: side)
                    .foregroundStyle(Ink.ink3.opacity(0.7))
            }
        }
        .accessibilityHidden(true)
    }
}
