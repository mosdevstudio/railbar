<p align="center">
  <img src="docs/banner.jpg" width="100%" alt="Railbar — Suivi de votre train SNCF en temps réel dans la barre des menus macOS" />
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>Français</strong>
  &nbsp;&nbsp;|&nbsp;&nbsp;
  Aperçus : <a href="docs/preview-tgv.png">TGV INOUI</a> · <a href="docs/preview-intercites.png">Intercités</a>
</p>

---

**Railbar** suit vos trains **TGV INOUI**, **OUIGO** et **Intercités** en direct depuis la barre des menus macOS grâce à une **vue 3D à l'échelle**, une **carte ferroviaire de France hors ligne**, la synchronisation **Calendrier Apple** et les retards **GTFS-RT hors Wi-Fi**. Application native macOS 14+ en Swift, SwiftUI et SceneKit — sans dépendance externe, binaire universel (`arm64` + `x86_64`), traduite automatiquement selon la langue du Mac (FR / EN).

Grandement inspirée par [derhuerst/sncf-wifi-portal-client](https://github.com/derhuerst/sncf-wifi-portal-client).

## Installation

### Homebrew

```bash
brew tap mosdevstudio/railbar https://github.com/mosdevstudio/railbar
brew trust mosdevstudio/railbar
brew install --cask railbar
```

### Téléchargement manuel

1. Téléchargez `Railbar.dmg` depuis la dernière [Release](../../releases/latest).
2. Ouvrez le `.dmg` et glissez **Railbar.app** dans **Applications**.
3. Au premier lancement (application non notarisée Apple Developer), ouvrez *Réglages Système → Confidentialité et sécurité → Ouvrir quand même* (ou exécutez `xattr -dr com.apple.quarantine /Applications/Railbar.app`).

## Fonctionnalités

- **Vue 3D à l'échelle** : modèles SceneKit interactifs pour TGV INOUI, OUIGO et Intercités — y compris les **TGV en Unité Multiple (2 rames couplées, voitures 11–18)**, repère `VOUS`, voiture `BAR` (TGV) et position du `CHARIOT` en direct (Intercités).
- **Carte ferroviaire hors ligne** : fond de carte de France, tracé ferroviaire lissé, étiquettes de villes et balise GPS en direct — fonctionne 100 % hors ligne sur le Wi-Fi du train.
- **Wi-Fi embarqué & services à bord** (`wifi.sncf`, `wifi.intercites.sncf`, `ouifi.sncf`) : vitesse GPS en direct, radar de couverture Wi-Fi, météo à destination, attente au bar et carte dépliable avec ruptures de stock, points d'intérêt proches, correspondances en gare d'arrivée et statistiques de trajet. Compatible VPN actif (fallback DNS local sur `en0`).
- **Hors Wi-Fi du train (4G/5G, TER, rames sans Wi-Fi)** : détection automatique du trajet en cours via Calendrier Apple (`EventKit`) et retards en temps réel depuis le flux public SNCF GTFS-RT (`transport.data.gouv.fr`, sans clé API), également fusionnés à bord si le routeur du train est en retard.
- **Calendrier Apple & alertes** : extrait automatiquement voiture, place, badge de classe et gare de descente (bascule *Mon trajet / Trajet global*), alerte 10 min avant votre arrêt, lancement au démarrage et vérification des mises à jour GitHub Releases.
- **Discrète** : icône vectorielle dédiée avec option *Masquer hors trajet* dans les réglages (relancer l'app la réaffiche à tout moment).

## Compilation depuis les sources

Prérequis : macOS 14+, Xcode Command Line Tools (Swift 6).

```bash
# Tests unitaires
swift test

# Compiler Railbar.app + Railbar.dmg (binaire universel)
./scripts/bundle.sh --dmg
```

## Confidentialité

Aucune donnée personnelle n'est envoyée à un serveur tiers. Les requêtes sortantes se limitent au portail local du train (`wifi.sncf` / `wifi.intercites.sncf` / `ouifi.sncf`), au flux public GTFS-RT de `transport.data.gouv.fr`, et à une vérification en lecture seule des releases GitHub pour les mises à jour. L'accès à Calendrier Apple est strictement local et en lecture seule.

## Retours & bugs

Un bug à bord ou une idée d'amélioration ? Ouvrez un ticket sur [GitHub Issues](https://github.com/mosdevstudio/railbar/issues/new/choose).

## Soutien

Railbar est gratuite et open source. Si elle vous est utile dans le train, vous pouvez soutenir son développement sur [Ko-fi](https://ko-fi.com/mosdevstudio).

## Licence

MIT — voir [LICENSE](LICENSE) et [CHANGELOG](CHANGELOG.md).
