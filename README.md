<p align="center">
  <img src="docs/banner.jpg" width="100%" alt="Railbar — Live SNCF train telemetry in your macOS menu bar" />
</p>

<p align="center">
  <strong>English</strong> · <a href="README.fr.md">Français</a>
  &nbsp;&nbsp;|&nbsp;&nbsp;
  Screenshots: <a href="docs/preview-tgv.png">TGV INOUI</a> · <a href="docs/preview-intercites.png">Intercités</a>
</p>

---

**Railbar** tracks your **TGV INOUI**, **OUIGO**, and **Intercités** trains live from the macOS menu bar with an interactive **real-scale 3D train view**, an **offline France rail map**, **Apple Calendar** seat sync, and **off-Wi-Fi GTFS-RT** live delays. Native macOS 14+ app built with Swift, SwiftUI, and SceneKit — zero external dependencies, Universal binary (`arm64` + `x86_64`).

Heavily inspired by [derhuerst/sncf-wifi-portal-client](https://github.com/derhuerst/sncf-wifi-portal-client).

## Installation

### Homebrew

```bash
brew tap mosdevstudio/railbar https://github.com/mosdevstudio/railbar
brew trust mosdevstudio/railbar
brew install --cask railbar
```

### Manual download

1. Download `Railbar.dmg` from the latest [Release](../../releases/latest).
2. Open the `.dmg` and drag **Railbar.app** to **Applications**.
3. On first launch (unsigned without a paid Apple Developer certificate), open *System Settings → Privacy & Security → Open Anyway* (or run `xattr -dr com.apple.quarantine /Applications/Railbar.app`).

## Features

- **Real-scale 3D train view**: interactive SceneKit models for TGV INOUI, OUIGO, and Intercités — including **coupled double TGV sets (coaches 11–18)**, `YOU` seat marker, `BAR` car marker (TGV), and live `TROLLEY` position (Intercités).
- **Offline live rail map**: dark telemetry map of France with live GPS beacon, rail corridor, and city labels — works 100% offline on train Wi-Fi.
- **Onboard Wi-Fi & services** (`wifi.sncf`, `wifi.intercites.sncf`, `ouifi.sncf`): live GPS speed, Wi-Fi coverage radar, destination weather, bar waiting time & expandable menu with stock availability, nearby landmarks, destination trainboard connections, and trip stats. Works even with a VPN active (local DNS fallback on `en0`).
- **Off train Wi-Fi (4G/5G, TER, trains without Wi-Fi)**: detects your active trip from Apple Calendar (`EventKit`) and pulls live delays from the public SNCF GTFS-RT feed (`transport.data.gouv.fr`, no API key required). GTFS-RT delays are also merged while onboard when the train router lags behind.
- **Apple Calendar & smart alerts**: automatically extracts coach, seat, class badge, and destination stop (*My trip / Full route* toggle), sends a 10-minute arrival alert, supports Launch at Login, and checks GitHub Releases for updates.
- **Unobtrusive**: custom monochrome menu bar icon with an optional *Hide when no train is active* setting (re-launching the app reveals it anytime).

## Build from source

Requirements: macOS 14+, Xcode Command Line Tools (Swift 6).

```bash
# Run unit tests
swift test

# Build Railbar.app + Railbar.dmg (Universal binary)
./scripts/bundle.sh --dmg
```

## Privacy

No personal data is sent to any third-party server. Outbound requests are strictly limited to the local train portal (`wifi.sncf` / `wifi.intercites.sncf` / `ouifi.sncf`), the public `transport.data.gouv.fr` GTFS-RT feed, and a read-only check on GitHub Releases for app updates. Apple Calendar access is strictly local and read-only.

## Feedback & bugs

Found a bug onboard or have a feature idea? Open an issue via [GitHub Issues](https://github.com/mosdevstudio/railbar/issues/new/choose).

## Support

Railbar is free and open source. If you find it useful on your train journeys, you can support its development on [Ko-fi](https://ko-fi.com/mosdevstudio).

## License

MIT — see [LICENSE](LICENSE) and [CHANGELOG](CHANGELOG.md).
