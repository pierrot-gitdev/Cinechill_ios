# Règles de développement — Cinechill iOS

## Écriture des chaînes visibles

### Pas de tiret cadratin dans les textes d'interface

**Aucune chaîne affichée à l'utilisateur ne contient de `—`.** Le tiret cadratin
employé comme ponctuation est devenu la marque de fabrique des textes écrits par
une IA ; il n'a pas sa place dans le produit, quel que soit le confort qu'il
apporte à la rédaction.

Un tiret ne se supprime pas, il se **réécrit** : le retirer seul laisse une
phrase bancale. Trois traitements couvrent tous les cas rencontrés.

| Ce que le tiret portait | Traitement | Exemple, dans l'app |
|---|---|---|
| Une explication qui suit | Deux-points | `Facultatif : laisse vide pour ne rien exclure.` |
| Une seconde proposition | Une phrase de plus | `%@ l'avait déjà vu. Rien ne lui a été envoyé.` |
| Une incise au milieu | Refonte de la phrase | `Plus besoin de passer 30 minutes à chercher quoi regarder le soir. Cinechill te propose un film à ton goût, sur tes plateformes.` |

En français, le deux-points prend une espace avant. En anglais, non
(`Optional: leave empty…`).

**Deux exceptions, et deux seulement :**

- Le `—` **isolé**, qui marque une valeur absente : année inconnue, film non
  noté, aucune plateforme. C'est une convention typographique de tableau, pas
  une tournure de phrase. Voir `MediaItem.displayYear`, `SwipeCard.voteAverageText`,
  `GalleryViewModel.monthTitle`.
- Le tiret demi-cadratin `–` dans une **plage numérique** : `1h30 – 2h`, `8 – 9`.

Contrôle :

```bash
grep -rn '"[^"]*—[^"]*"' $(find Cinechill_iOS -name "*.swift") | grep -v '"—"'
python3 -c "import json;d=json.load(open('Cinechill_iOS/Localizable.xcstrings'))['strings'];print([k for k in d if '—' in k])"
```

Les deux doivent rendre le vide.

### On tutoie, partout

**Aucune chaîne visible ne vouvoie.** L'application dit « tu », « ton », « te ».
Le vouvoiement tenait l'app entière jusqu'au 12 août 2026 ; il a été retiré d'un
bloc, sur 182 chaînes, parce qu'un produit qui cherche un film pour la soirée de
quelqu'un n'a aucune raison de lui parler comme un formulaire administratif.

Le passage ne se fait pas au pronom seul : les formes verbales suivent
(« Réessayez » devient « Réessaie », « Choisissez » devient « Choisis »,
« Balayez » devient « Balaie »).

**Une seule exception**, et elle n'en est pas vraiment une : le « vous » de
**groupe**, quand la phrase s'adresse aux personnes devant l'écran et non à celle
qui tient le téléphone. `Vous êtes combien ce soir ?` est correct et doit le
rester.

Contrôle, qui doit rendre le vide :

```bash
python3 -c "import json,re;d=json.load(open('Cinechill_iOS/Localizable.xcstrings'))['strings'];print([k for k in d if re.search(r'\b(vous|votre|vos)\b',k,re.I)])"
```

### Le registre général

Les textes disent une **conséquence**, jamais un mécanisme, et jamais un
encouragement creux. « Ce qui n'est pas chez toi ne te sera pas proposé »
plutôt que la liste des écrans qui consomment le réglage. Une ligne qui ne se
résume pas honnêtement coûte plus cher que pas de ligne du tout.

L'application parle à la première personne du pluriel indéfinie (« on cherche »,
« on te dira »), jamais « je ».

### Vocabulaire

- **Plateforme**, jamais « abonnement », pour les services de streaming.
  « Abonnés » et « Abonnements » restent réservés au Hall, où ils désignent des
  personnes.
- Bannis de l'interface, gardés dans les commentaires de code : « séance »,
  « cadre », « cadran », « vivier », « trait ».

## Localisation

Toute chaîne visible passe par le catalogue `Cinechill_iOS/Localizable.xcstrings`
(source `fr`, traductions `en`).

- **La clé est le texte français lui-même**, pas un identifiant sémantique.
- **Tout appel porte `bundle: .app`** : `String(localized: "…", bundle: .app)` ou
  `Text("…", bundle: .app)`. Sans lui la chaîne suit la langue du système au lieu
  du sélecteur des réglages. Un littéral nu est un bug, y compris dans `Text`.
- Les API qui n'acceptent pas de bundle (`Button`, `Label`, `.alert`,
  `.accessibilityLabel/Hint/Value`) reçoivent une chaîne déjà résolue.
- `Text(verbatim:)` pour ce qui ne se traduit pas : nombres, « Cinechill »,
  `@pseudo`.
- Le catalogue s'édite **à la main** (script Python), en conservant le format
  d'Xcode : indentation de 2, séparateur `" : "`, pas de retour à la ligne final.
  Réécrire une chaîne française **renomme sa clé** : il faut alors retirer
  l'ancienne entrée et en créer une neuve, valeurs `fr` et `en` mises à jour
  ensemble.
- **L'ordre des clés est celui d'Xcode.** Il retrie le catalogue au build,
  selon sa propre règle (ponctuation ignorée, nombres comparés en nombres).
  On commite cet ordre tel quel, sans le défaire. Une clé ajoutée à la main
  se place au plus près de son rang, Xcode la range au build suivant.

## Jamais de `static let` pour une chaîne localisée

Une propriété statique n'est initialisée qu'une fois par processus : la chaîne y
est résolue au premier accès et n'en bouge plus. Changer de langue rebâtit bien
la hiérarchie de vues (`.id(language.selection)` à la racine), mais la mémoire
d'un `static` survit à cette reconstruction, et le texte reste dans la langue du
tout premier affichage. **Toujours une propriété calculée.** Le défaut a déjà été
corrigé sur `AppTabBar` ; ne pas le réintroduire.

## Les commits

**Un commit par session de travail, pas par sujet.** Découper chaque
changement dans son propre commit coûte du temps et des manipulations
(fichiers partagés reconstruits, catalogue mis en scène par étapes) sans
rien apporter. Ce qui a été fait ensemble part ensemble.

- **Titre en anglais**, précis, avec le type en tête : `feat:`, `fix:`,
  `refactor:`, `chore:`, `docs:`. Il dit ce que contient le commit, pas
  seulement le sujet : `feat: in-app trailers, friend recommendations and
  clearer film detail actions`.
- **Corps en liste à puces**, en anglais, dès que le commit couvre plus d'une
  chose : une puce par changement, qui dit ce qui a été fait et où.
- Un commit qui ne fait qu'une chose peut se contenter du titre.
- Le *pourquoi* détaillé reste dans les commentaires du code, où il se relit
  au moment où l'on modifie la ligne.

Exemple :

```
feat: settings cleanup, in-app trailers and friend recommendations

- Settings: hide the contact address, drop the account email and TMDB notice
- Sign-up: remove personal placeholders from name, email and handle fields
- Film detail: show where the film is stored, make "Recommend" the main action
- Trailers: play in-app on film, series and season pages
- Notifications panel: open the follower's profile or the film on tap
- Public profile: recommend a film from your gallery to someone you follow
- Home: fix the missing fourth poster in lazy rails
```

## Le build appartient à Pierre

Ne jamais lancer `xcodebuild` ni le simulateur. Pierre compile lui-même sur
Xcode et rapporte les erreurs.

## Préférences de travail de Pierre

Ces règles venaient du fichier personnel `~/.claude/CLAUDE.md`. Elles vivent ici depuis le
25 novembre 2026 : les dépôts Footbar ont leur propre playbook.

### Langue

Répondre à Pierre en français. Le code, les commits et les noms de variables restent en anglais.

### Jamais de push

Aucun `git push`, vers aucun remote, même quand on demande de « publier » ou de « déployer ».
S'arrêter au commit local et donner la commande à lancer. C'est toujours Pierre qui pousse.

### Skills de design, sans qu'on le demande

Sur tout travail d'interface (créer, retoucher, auditer un écran ou un composant), charger et
appliquer d'office les skills qui s'appliquent, avant d'écrire du code et avant de dire que c'est
fini.

- `impeccable` : toute création, refonte, critique ou audit d'un écran ou d'un composant. Lancer
  d'abord `impeccable context --target <fichier>`, lire `craft-floor.md` avant d'éditer, et passer
  `impeccable detect` sur ce qui a changé avant de livrer.
- `emil-design-eng` : chaque création ou retouche d'UI (animer ou non selon la fréquence, retour à
  l'appui, courbes ease-out, moins de 300 ms, mouvement réduit, chiffres tabulaires).
- `break-ui` : tout écran qui affiche des données, testé en pire cas réaliste et en vide avant
  d'être livré (noms longs et accentués, champs absents, 0 et 1 pour les pluriels, listes vides et
  très longues, petits et grands écrans).
- `apple-design` : gestes, ressorts, feuilles, matières, typographie.
- `animation-vocabulary` : pour nommer un effet.
- `write-swift` : tout code Swift.

Ces skills parlent souvent web : en garder les principes, transposés en SwiftUI/UIKit.

Pire cas natif : texte agrandi au maximum (Dynamic Type AX5), plus petit écran (iPhone SE),
allemand, mode sombre, réduction des animations. Prévoir un jeu de données pire cas et vide
derrière un interrupteur de debug.

`review-animations` est réservé à Pierre (`/review-animations`) : le lui proposer, ne pas l'imiter.

### Texte : `stop-slop`, toujours

Sur tout texte écrit pour un humain (libellés, fichiers de traduction, maquettes, vidéos,
documents, messages), charger le skill `stop-slop` avant d'écrire et relire le résultat avec lui
avant de livrer. Des phrases simples qui décrivent, jamais de figure de style ni de formule
ramassée, pas de question rhétorique dans l'interface.

### Vidéo de présentation : `brag-slim`

Pour une vidéo de présentation, de lancement, de démo ou un Reel de l'app, charger le skill
`brag-slim` avant toute autre étape et suivre sa méthode. Les livrables ne vont jamais dans le
dépôt : ils s'écrivent dans `~/Desktop/Cinechill-video-lancement/`, un sous-dossier par version.
Les `node_modules` restent hors du Bureau.

Quand de l'UI ou du texte est livré, dire en une ligne quels skills ont été appliqués.
