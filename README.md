# TachiPad

Lecteur de mangas pour iPad (iOS 12.2 et plus, testé pour iOS 12.5.8), inspiré de Tachimanga.
Source : l'API publique et gratuite de **MangaDex**.

## Fonctions
- **Explorer** : Populaires / Récents / Nouveautés + recherche, défilement infini
- **Fiche manga** : couverture, auteurs, statut, description, tags, liste des chapitres (tri, lu/non lu par glissement)
- **Lecteur** : pages droite→gauche (manga), gauche→droite, ou vertical (webtoon) ; zoom par pincement ;
  touche les bords pour tourner la page, le centre pour afficher/masquer les menus ; curseur de pages ;
  passage automatique au chapitre suivant
- **Bibliothèque**, **progression sauvegardée**, **historique**
- **Réglages** : langue (français par défaut), mode de lecture, économie de données, vider le cache
- Images réduites à la taille de l'écran pour tenir dans 1 Go de RAM (iPad Air 1, mini 2/3)

## Ajouter tes propres sources (onglet Sources → ＋)
- **Catalogue OPDS** : Komga, Kavita, Calibre-Web, Ubooquity… (identifiant/mot de passe possibles).
  Navigation par dossiers, recherche, lecture en streaming (OPDS-PSE) ou fichiers CBZ.
  Les serveurs locaux en http:// (ex. Komga sur ton PC) sont autorisés.
- **Dépôt JSON** (façon CloudStream) : un lien vers un fichier qui liste plusieurs catalogues, ajoutés d'un coup.
  Voir `exemple-depot.json`. Tu peux héberger ce fichier gratuitement dans ton dépôt GitHub
  (bouton **Raw** pour obtenir le lien direct).
- Astuce gratuite : installe **Komga** sur ton PC, mets-y tes CBZ, puis ajoute
  `http://IP-de-ton-PC:25600/opds/v1.2/catalog` dans TachiPad (même Wi-Fi).

## Obtenir le fichier .ipa sans Mac (gratuit)
1. Crée un compte sur https://github.com
2. Crée un nouveau dépôt (bouton **New**), de préférence **Public** (les minutes macOS sont illimitées en public).
3. Clique sur **uploading an existing file** et glisse **tout le contenu** de ce dossier
   (y compris le dossier caché `.github` — si ton navigateur le cache, voir plus bas). Valide avec **Commit changes**.
4. Onglet **Actions** → le workflow **Build IPA** démarre tout seul (~5 min). Sinon : **Build IPA** → **Run workflow**.
5. Quand c'est vert ✅, ouvre l'exécution, descends à **Artifacts** et télécharge **TachiPad-ipa** (un .zip contenant `TachiPad.ipa`).

> Si le dossier `.github` n'a pas été envoyé : dans le dépôt, **Add file → Create new file**,
> nom `.github/workflows/build.yml`, et colle le contenu du fichier `build.yml` fourni.

## Installer sur l'iPad depuis Windows (gratuit)
1. Installe **iTunes** (version du site d'Apple, pas Microsoft Store) et **Sideloadly** (https://sideloadly.io).
2. Branche l'iPad en USB, fais « Se fier à cet ordinateur ».
3. Dans Sideloadly : glisse `TachiPad.ipa`, entre ton identifiant Apple (un compte gratuit suffit), clique **Start**.
4. Sur l'iPad : **Réglages → Général → Gestion des appareils** (ou « Profils ») → ton identifiant → **Faire confiance**.

⚠️ Avec un compte Apple gratuit, l'app expire au bout de **7 jours** : refais l'étape 3 (tes données sont conservées).

## Modifier l'app
Le code est en Swift/UIKit dans `Sources/`. Chaque envoi sur GitHub recompile automatiquement un nouvel .ipa.
