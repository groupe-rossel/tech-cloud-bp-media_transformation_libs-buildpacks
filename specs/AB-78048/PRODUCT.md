# Installation sélective des bibliothèques multimédias

**Ticket :** AB#78048

## Résumé

Cette fonctionnalité permet de configurer les utilitaires fournis par le buildpack avec `BP_MTL_OPTIONS`. Une application peut demander un sous-ensemble des bibliothèques prises en charge ou toutes les bibliothèques. Si la variable est absente ou vide, le buildpack est écarté lors de la détection.

## Comportement

1. Le buildpack continue de prendre en charge Linux amd64 avec glibc uniquement. Pour sélectionner `librsvg`, `poppler`, `libvips-tools` ou `ffmpeg`, l’image CNB de build doit fournir `apt-get` et `dpkg-deb` ainsi que les paquets requis dans ses dépôts APT. L’image d’exécution doit utiliser la même distribution et la même version, avec une libc compatible. Une image de build ne fournissant pas les outils APT requis n’est pas détectée si une bibliothèque native est sélectionnée.
2. `BP_MTL_OPTIONS` définit la sélection. Si la variable est absente ou vide, aucune bibliothèque n’est sélectionnée et la détection renvoie « non applicable » (`100`). Si aucun autre groupe de buildpacks ne peut prendre en charge l’application, la détection globale CNB échoue.
3. Si l’unique entrée non vide est `all`, toutes les bibliothèques prises en charge sont sélectionnées : `exiftool`, `librsvg`, `poppler`, `libvips-tools` et `ffmpeg`.
4. Toute autre valeur non vide est une liste de noms de bibliothèques séparés par des points-virgules. Les noms sont sensibles à la casse et doivent correspondre exactement aux identifiants minuscules de la liste ci-dessus. Les espaces au début et à la fin sont supprimés, les entrées vides sont ignorées et les doublons n’ont aucun effet.
5. `all` n’est valide que s’il s’agit de l’unique entrée non vide. Un nom inconnu ou une valeur combinée telle que `all;ffmpeg` constitue une configuration invalide : la détection échoue en indiquant la valeur concernée, et aucune installation ne démarre.
6. L’ordre des noms dans `BP_MTL_OPTIONS` ne détermine pas l’ordre d’installation. L’ensemble sélectionné est toujours traité dans l’ordre fixe suivant :
   1. `exiftool`
   2. `librsvg`
   3. `poppler`
   4. `libvips-tools`
   5. `ffmpeg`
7. Seules les bibliothèques sélectionnées sont traitées par leur script d’installation dédié. Il est possible de sélectionner uniquement `libvips-tools` : cela ne sélectionne pas et ne lance pas implicitement les scripts dédiés à `librsvg` ou à `poppler`. Le gestionnaire de paquets peut toutefois installer des dépendances transitives de `libvips-tools` ; `BP_MTL_OPTIONS` ne garantit pas leur exclusion stricte.
8. `librsvg` et `poppler` sont sélectionnables indépendamment. Lorsque `libvips-tools` est sélectionné avec `librsvg`, la prise en charge du SVG via librsvg est disponible ; lorsqu’il est sélectionné avec `poppler`, la prise en charge du PDF via poppler est disponible. Sélectionner les deux active les deux moteurs demandés. Il faut vérifier que la version empaquetée de libvips fournit les capacités sélectionnées.
9. Si `exiftool` est sélectionné, son comportement actuel de résolution des versions, de vérification des sommes de contrôle et de prise en charge facultative de `BP_EXIFTOOL_MAJOR_VERSION` est conservé. ExifTool n’est plus installé par défaut lorsqu’il n’est pas sélectionné.
10. Toute erreur lors de l’installation d’une bibliothèque sélectionnée fait échouer la construction CNB. Le buildpack ne doit pas signaler un succès en omettant silencieusement une bibliothèque demandée.
