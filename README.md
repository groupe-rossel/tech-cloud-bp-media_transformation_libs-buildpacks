# ExifTool and Media Libraries Buildpack

This Cloud Native Buildpack installs a standalone [ExifTool](https://exiftool.org/) binary and optional media tools on Linux amd64 (glibc).

It does **not** install Perl on the stack. The binary is built and published by this repository (PAR::Packer, amd64/glibc) and embeds its own runtime.

The packaging pipeline is adapted from [pulsejet/exiftool-bin](https://github.com/pulsejet/exiftool-bin) at commit [`a796daa`](https://github.com/pulsejet/exiftool-bin/commit/a796daa98a47505db132e031837692313481850a) (see [`docs/exiftool-bin-release.md`](docs/exiftool-bin-release.md)).

## Requirements

- Target: `linux` / `amd64` / **glibc** only (musl and aarch64 are out of scope for v1)
- Native media tools require `apt-get`, `dpkg-deb`, and the required packages in the build image’s APT repositories; the run image must use the same distribution and version with a compatible libc
- CNB API `0.8`

## Artefact resolution

When `exiftool` is selected, `scripts/install-exiftool.sh` resolves a GitHub Release of this repository, then:

1. Downloads `SHA256SUMS` from that release
2. Reads the SHA-256 for `exiftool-amd64-glibc`
3. Downloads the binary and verifies the checksum (hard-fail on mismatch)
4. Installs it in a CNB layer marked `cache = true`; the release and binary are resolved and downloaded on each build

### Optional: `BP_EXIFTOOL_MAJOR_VERSION`

| Valeur | Comportement |
|---|---|
| unset | dernière release (`/releases/latest`) |
| entier ≥ `13` | dernière release de cette majeure (`13.x` → max `13.*` via `sort -V`) |

Contraintes : entier uniquement (`^[0-9]+$`), valeur **≥ 13**. Sinon le build échoue. Si aucune release n’existe pour la majeure demandée, échec hard.

No full version/SHA pin in `scripts/install-exiftool.sh`. New binary releases are picked up automatically on the next CNB build (within the selected major, if set).

Download pattern (after resolution):

```text
https://github.com/groupe-rossel/tech-cloud-bp-media_transformation_libs-buildpacks/releases/download/<version>/exiftool-amd64-glibc
https://github.com/groupe-rossel/tech-cloud-bp-media_transformation_libs-buildpacks/releases/download/<version>/SHA256SUMS
```

## Binary release pipeline

Nightly cron + `workflow_dispatch` publish `exiftool-amd64-glibc` to this repo’s GitHub Releases.

Full documentation (CI jobs, local build, buildpack consumption, verification):

→ [`docs/exiftool-bin-release.md`](docs/exiftool-bin-release.md)

## Usage

Use this repository as a standalone custom buildpack. Detection checks **linux / amd64 / glibc** and the selected options in `BP_MTL_OPTIONS`. An absent or empty value makes this buildpack non-applicable (`exit 100`); if it is the only buildpack, the CNB build will then fail detection.

## Sélection des bibliothèques multimédias

`BP_MTL_OPTIONS` définit les outils installés :

- Variable absente ou vide : aucune bibliothèque n’est installée et la détection renvoie `100`.
- `all` : sélectionne les cinq bibliothèques.
- Sinon : liste de noms exacts séparés par `;`. Les espaces périphériques et entrées vides sont ignorés; les doublons n’ont pas d’effet. Les noms sont sensibles à la casse.

Exemple :

```text
BP_MTL_OPTIONS="exiftool;ffmpeg;librsvg"
```

La configuration est exécutée dans l’ordre canonique, indépendamment de l’ordre fourni : `exiftool`, `librsvg`, `poppler`, `libvips-tools`, `ffmpeg`. Un nom inconnu, ou `all` combiné à un autre nom, fait échouer la détection avant toute installation.

Chaque bibliothèque a son propre script et son layer CNB. Pour les outils natifs, le buildpack télécharge les paquets avec APT puis les extrait dans ces layers sans modifier le système de fichiers du builder et sans exécuter les scripts de maintenance des `.deb`. Les dépendances transitives sont incluses dans le layer de l’outil; la libc provient de l’image d’exécution. L’image de build doit fournir `apt-get`, `dpkg-deb` et les paquets requis dans ses dépôts APT. L’image d’exécution doit utiliser la même distribution et la même version avec une libc compatible; elle n’a pas besoin d’APT.

`libvips-tools` peut être sélectionné seul. Si `librsvg` ou `poppler` sont aussi sélectionnés, l’installation vérifie respectivement que libvips expose le chargement SVG (`svgload`) ou PDF (`pdfload`). Lorsque le paquet fournit des modules libvips dynamiques, ils sont placés dans le chemin relocalisé attendu par `VIPSHOME`; certaines distributions, comme Ubuntu Jammy, intègrent ces loaders dans la bibliothèque et ne fournissent pas de répertoire de modules séparé. Les répertoires `bin` et `lib` des layers sont exposés automatiquement dans `PATH` et `LD_LIBRARY_PATH` par le cycle de vie CNB, en build comme au lancement. Les paquets de distribution peuvent toutefois fournir les dépendances nécessaires de manière transitive même si leurs installateurs dédiés ne sont pas sélectionnés.

`exiftool` conserve la résolution de release, la vérification SHA-256 et l’option `BP_EXIFTOOL_MAJOR_VERSION`, mais n’est plus installé par défaut.

Après avoir sélectionné ExifTool, vérifiez :

```sh
exiftool -ver
```

## Deployment

Increment the buildpack version in `buildpack.toml` whenever the buildpack contract changes (layer env, detect/build behaviour, download/resolution logic), so builders do not reuse a stale buildpack artefact.

## Spécifications

Le contrat détaillé est décrit dans la [spécification produit AB-78048](specs/AB-78048/PRODUCT.md) et la [spécification technique](specs/AB-78048/TECH.md).
