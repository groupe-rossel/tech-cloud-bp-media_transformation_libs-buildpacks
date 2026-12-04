# Installation sélective des bibliothèques multimédias — Spécification technique

**Ticket :** AB#78048
**Comportement produit :** [PRODUCT.md](PRODUCT.md)

## Contexte

Le dépôt a été examiné au commit `214cd29476c11fdca1536ab71f4511684d8a4cd1`.

- [`bin/detect` vérifie Linux/amd64/glibc et ne déclare actuellement qu’ExifTool](https://github.com/groupe-rossel/tech-cloud-bp-media_transformation_libs-buildpacks/blob/214cd29476c11fdca1536ab71f4511684d8a4cd1/bin/detect#L10-L42). L’argument contenant l’environnement de la plateforme n’est pas utilisé actuellement.
- [`bin/build` crée une couche ExifTool et résout, télécharge et vérifie sa publication](https://github.com/groupe-rossel/tech-cloud-bp-media_transformation_libs-buildpacks/blob/214cd29476c11fdca1536ab71f4511684d8a4cd1/bin/build#L9-L20). Le script gère également `BP_EXIFTOOL_MAJOR_VERSION` aux [lignes 43–60](https://github.com/groupe-rossel/tech-cloud-bp-media_transformation_libs-buildpacks/blob/214cd29476c11fdca1536ab71f4511684d8a4cd1/bin/build#L43-L60) et ajoute la couche ExifTool au `PATH` de build et de lancement aux [lignes 121–133](https://github.com/groupe-rossel/tech-cloud-bp-media_transformation_libs-buildpacks/blob/214cd29476c11fdca1536ab71f4511684d8a4cd1/bin/build#L121-L133).
- [`buildpack.toml` cible Linux amd64 et utilise l’API CNB 0.8](https://github.com/groupe-rossel/tech-cloud-bp-media_transformation_libs-buildpacks/blob/214cd29476c11fdca1536ab71f4511684d8a4cd1/buildpack.toml#L1-L10).
- Le dépôt ne contient actuellement ni installateur de paquets natifs ni suite de tests. Le script de publication actuel ne compile que le binaire autonome ExifTool.

La détection CNB sélectionne les buildpacks et valide leurs contributions au plan de build ; l’installation a lieu plus tard dans `bin/build`. Une sélection vide doit donc renvoyer le code de détection `100`, tandis qu’une sélection invalide doit produire une erreur et non un simple résultat « non applicable ». Voir la [phase de détection CNB](https://buildpacks.io/docs/concepts/components/lifecycle/detect/) et la [documentation du plan de build](https://buildpacks.io/docs/for-buildpack-authors/concepts/build-plan/).

La documentation amont de libvips présente `librsvg` et `poppler-glib` comme deux dépendances facultatives distinctes pour la prise en charge des formats, avec un repli vers ImageMagick si l’une d’elles est absente ([dépendances facultatives de libvips](https://github.com/libvips/libvips/blob/master/README.md#optional-dependencies)). Les paquets Ubuntu précompilés `libvips42` pour [Jammy](https://packages.ubuntu.com/jammy/libvips42) et [Noble](https://packages.ubuntu.com/noble/libvips42t64) dépendent des deux bibliothèques d’exécution. Sélectionner uniquement l’installateur `libvips-tools` ne garantit donc pas l’absence de paquets transitifs.

## Changements proposés

1. Ajouter un résolveur d’options partagé dans `scripts/`, appelé par `bin/detect` et `bin/build`. Il analyse `BP_MTL_OPTIONS`, valide les identifiants, élimine les doublons et renvoie les bibliothèques sélectionnées dans l’ordre canonique. Les deux phases doivent interpréter l’entrée de façon identique.
2. Modifier `bin/detect` pour conserver les vérifications actuelles de la plateforme, puis résoudre les options. Renvoyer `100` si aucune bibliothèque n’est sélectionnée. Pour une sélection valide et non vide, écrire dans le plan des entrées `provides` et `requires` uniquement pour les noms sélectionnés. Une valeur invalide doit produire un message explicite et un code de retour signalant une erreur de détection.
3. Transformer `bin/build` en orchestrateur. Valider la sélection avant de créer la moindre couche, puis appeler les scripts d’installation sélectionnés dans l’ordre canonique. Si `bin/build` est lancé en dehors du cycle de détection normal, une sélection vide doit rester sans effet.
4. Fournir un script par bibliothèque : `scripts/install-exiftool.sh`, `scripts/install-librsvg.sh`, `scripts/install-poppler.sh`, `scripts/install-libvips-tools.sh` et `scripts/install-ffmpeg.sh`. Déplacer dans le script ExifTool la gestion actuelle des publications sans changer la vérification des sommes de contrôle ni le comportement de `BP_EXIFTOOL_MAJOR_VERSION`. Chaque script ne gère que le contenu de la couche et l’environnement d’exécution de sa bibliothèque.
5. Chaque script d’installation écrit dans sa propre couche CNB, sous le répertoire de couches fourni, sans modifier le système de fichiers global du builder. Les couches doivent rendre les outils sélectionnés disponibles dans les environnements de build et de lancement requis. Le script `libvips-tools` n’appelle pas implicitement les scripts `librsvg` ou `poppler` ; le gestionnaire de paquets peut néanmoins installer leurs bibliothèques d’exécution comme dépendances transitives.
6. Conserver l’ordre fixe `exiftool` → `librsvg` → `poppler` → `libvips-tools` → `ffmpeg`, quel que soit l’ordre de l’entrée. Lorsque libvips est sélectionné avec `librsvg`, `poppler` ou les deux, vérifier que le paquet effectivement installé fournit les capacités SVG/PDF correspondantes.
7. Incrémenter la version du buildpack dans `buildpack.toml` pour refléter le changement de contrat. Maintenir le README à jour sur la différence entre le comportement actuel et le comportement spécifié, et y référencer ces specs.

### Décisions de packaging

Les paquets natifs sont obtenus depuis les dépôts APT configurés dans l’image de build, avec `apt-get update`, puis `apt-get --download-only --no-install-recommends --reinstall`. Les répertoires d’état, d’index et de cache APT ainsi que la base de statut dpkg vide sont isolés sous un répertoire temporaire. Cela force la résolution de la fermeture de dépendances sans modifier le système du builder ni s’appuyer sur les paquets déjà présents uniquement dans son image de build. Les fichiers `.deb` sont extraits avec `dpkg-deb --extract`; aucun script de maintenance des paquets n’est exécuté. Le paquet `libc6` n’est pas extrait : la libc fournie par l’image d’exécution doit être compatible avec la distribution et la version des paquets APT téléchargés.

Les identifiants de paquets utilisés sont `librsvg2-bin`, `poppler-utils`, `libvips-tools` et `ffmpeg`. Les bibliothèques partagées sont exposées sous `lib` et les exécutables explicitement pris en charge sous `bin` dans chaque layer CNB; le cycle de vie CNB ajoute automatiquement ces répertoires à `LD_LIBRARY_PATH` et `PATH` dans les phases build et launch. Pour libvips, les répertoires de modules sont reliés au chemin de relocalisation calculé à partir du `VIPSHOME` du layer lorsqu’ils existent. Certaines distributions, dont Ubuntu Jammy, intègrent les loaders à la bibliothèque libvips et ne fournissent aucun répertoire de modules séparé; cette absence n’est pas une erreur. `VIPSHOME` est configuré pour les phases build et launch dans les deux cas.

La sélection d’un outil natif exige `apt-get` et `dpkg-deb` dans l’image de build; la détection renvoie `100` si l’un d’eux manque. Le buildpack télécharge les paquets pour la distribution/version de l’image de build : l’image d’exécution doit donc être basée sur la même distribution et la même version, avec une libc compatible. L’image d’exécution n’a pas besoin d’inclure APT. Les images CNB standard respectant la même cible de build/run répondent à cette contrainte. Le buildpack ne promet pas la prise en charge de cibles glibc arbitraires pour ces outils natifs.

## Tests et validation

Le dépôt ne disposait pas d’infrastructure de test. Ajouter des tests shell utilisant des scripts et commandes APT simulés afin de valider le contrat de sélection et la matérialisation des layers sans accès réseau ni installation de paquets.

- Tester les valeurs absentes ou vides, `all`, chaque nom pris en charge, les sous-ensembles fournis dans un ordre non canonique, les espaces, les entrées vides, les doublons, les noms inconnus et `all` combiné à un autre nom. Une configuration invalide doit échouer avant l’appel de tout script d’installation.
- Vérifier que la détection renvoie `100` pour une sélection vide, n’écrit que les entrées sélectionnées dans le plan pour une sélection valide, conserve le comportement prévu pour les plateformes non prises en charge et signale les valeurs invalides comme des erreurs.
- Vérifier que l’orchestrateur appelle uniquement les scripts sélectionnés, une seule fois chacun et dans l’ordre canonique. Confirmer que la contrainte de version ExifTool n’est appliquée que si ExifTool est sélectionné.
- Sur un builder CNB pris en charge, vérifier que les exécutables sélectionnés sont accessibles dans les environnements de build et de lancement concernés et qu’une erreur d’installation fait échouer le build.
- Utiliser des fichiers SVG et PDF de test pour vérifier les combinaisons libvips suivantes : `libvips-tools` avec `librsvg`, avec `poppler`, et avec les deux. Vérifier que `libvips-tools` seul reste une sélection valide, sans supposer que son gestionnaire de paquets exclura les dépendances transitives.

Ces vérifications couvrent les invariants numérotés de [PRODUCT.md](PRODUCT.md), en particulier la sélection et le traitement des entrées invalides (2–5), l’ordre et les capacités de libvips (6–8), ainsi que la compatibilité ExifTool et les erreurs d’installation (9–10).

## Parallélisation

Ne pas répartir ce travail entre plusieurs agents en parallèle. Le résolveur d’options, le plan CNB de détection, l’orchestrateur et les scripts d’installation ordonnés partagent le même contrat de sélection ; une implémentation menée de bout en bout évitera les incohérences de noms, de plans et d’ordre d’installation.
