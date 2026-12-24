<p align="center">
  <img src="Resources/logo.png" width="88" alt="Railbar" />
</p>

<h1 align="center">Railbar</h1>

<p align="center">
  Suivez votre train SNCF en temps réel depuis la barre des menus macOS.
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>Français</strong>
</p>

<p align="center">
  <img src="docs/preview-tgv.png" width="320" alt="Railbar — TGV INOUI" />
  &nbsp;&nbsp;
  <img src="docs/preview-intercites.png" width="320" alt="Railbar — Intercités" />
</p>

---

Application native macOS en Swift, SwiftUI et SceneKit. Sans dépendance externe, binaire universel (`arm64` + `x86_64`), traduite automatiquement selon la langue du Mac (FR / EN).

Grandement inspirée par [derhuerst/sncf-wifi-portal-client](https://github.com/derhuerst/sncf-wifi-portal-client).

## Installation

### Homebrew

```bash
brew tap mosdevstudio/railbar https://github.com/mosdevstudio/railbar
brew install --cask railbar
```

### Téléchargement manuel

1. Téléchargez `Railbar.dmg` depuis la dernière [Release](../../releases/latest).
2. Ouvrez le `.dmg` et glissez **Railbar.app** dans **Applications**.
3. Au premier lancement (application non notarisée Apple Developer), ouvrez *Réglages Système → Confidentialité et sécurité → Ouvrir quand même* (ou exécutez `xattr -dr com.apple.quarantine /Applications/Railbar.app`).

## Fonctionnement

- **À bord sur le Wi-Fi SNCF** (`wifi.sncf`, `wifi.intercites.sncf`, `ouifi.sncf`) : vitesse GPS en direct, distance restante, liste complète des gares et progression. Fonctionne aussi avec un VPN actif (fallback DNS local sur `en0`).
- **Hors Wi-Fi du train (4G/5G, TER, rames sans Wi-Fi)** : détection automatique du trajet en cours via Calendrier Apple (`EventKit`) et retards en temps réel depuis le flux public SNCF GTFS-RT (`transport.data.gouv.fr`, sans clé API).
- **Retards fusionnés** : les retards GTFS-RT sont aussi fusionnés à bord lorsque le routeur du train est en retard de synchronisation.
- **Calendrier Apple** : extrait automatiquement voiture, place, classe et gare de descente (bascule *Mon trajet / Trajet global*). Un mode secours par code dossier reste disponible si aucun billet n'est présent dans Calendrier.
- **Discrète** : n'apparaît dans la barre des menus que lorsqu'un train est actif.

## Compilation depuis les sources

Prérequis : macOS 14+, Xcode Command Line Tools (Swift 6).

```bash
# Tests unitaires
swift test

# Compiler Railbar.app + Railbar.dmg (binaire universel)
./scripts/bundle.sh --dmg
```

## Confidentialité

Aucune donnée n'est envoyée à un serveur tiers. Les seules requêtes sortantes visent le portail local du train (`wifi.sncf` / `wifi.intercites.sncf` / `ouifi.sncf`) et le flux public GTFS-RT de `transport.data.gouv.fr`. L'accès à Calendrier Apple est strictement local et en lecture seule.

## Soutien

Railbar est gratuite et open source. Si elle vous est utile dans le train, vous pouvez soutenir son développement sur [Ko-fi](https://ko-fi.com/mosdevstudio).

## Licence

MIT — voir [LICENSE](LICENSE).
