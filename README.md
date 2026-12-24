<p align="center">
  <img src="Resources/logo.png" width="88" alt="Railbar" />
</p>

<h1 align="center">Railbar</h1>

<p align="center">
  Track your SNCF train in real time from the macOS menu bar.
</p>

<p align="center">
  <strong>English</strong> · <a href="README.fr.md">Français</a>
</p>

<p align="center">
  <img src="docs/preview-tgv.png" width="320" alt="Railbar — TGV INOUI" />
  &nbsp;&nbsp;
  <img src="docs/preview-intercites.png" width="320" alt="Railbar — Intercités" />
</p>

---

Native macOS app built with Swift, SwiftUI, and SceneKit. Zero external dependencies, Universal binary (`arm64` + `x86_64`).

Heavily inspired by [derhuerst/sncf-wifi-portal-client](https://github.com/derhuerst/sncf-wifi-portal-client).

## Installation

### Homebrew

```bash
brew tap mosdevstudio/railbar https://github.com/mosdevstudio/railbar
brew install --cask railbar
```

### Manual download

1. Download `Railbar.dmg` from the latest [Release](../../releases/latest).
2. Open the `.dmg` and drag **Railbar.app** to **Applications**.
3. On first launch (unsigned without a paid Apple Developer certificate), open *System Settings → Privacy & Security → Open Anyway* (or run `xattr -dr com.apple.quarantine /Applications/Railbar.app`).

## How it works

- **Onboard SNCF Wi-Fi** (`wifi.sncf`, `wifi.intercites.sncf`, `ouifi.sncf`): live GPS speed, remaining distance, full stop timeline, and journey progress. Works even with a VPN active (local DNS fallback on `en0`).
- **Off train Wi-Fi (4G/5G, TER, trains without Wi-Fi)**: detects your active trip from Apple Calendar (`EventKit`) and pulls live delays from the public SNCF GTFS-RT feed (`transport.data.gouv.fr`, no API key required).
- **Merged delays**: GTFS-RT delays are also merged while on train Wi-Fi when the onboard router lags behind live traffic data.
- **Apple Calendar**: automatically extracts coach, seat, class, and destination stop (*My trip / Full route* toggle).
- **Unobtrusive**: only appears in the menu bar when a train is active.

## Build from source

Requirements: macOS 14+, Xcode Command Line Tools (Swift 6).

```bash
# Run unit tests
swift test

# Build Railbar.app + Railbar.dmg (Universal binary)
./scripts/bundle.sh --dmg
```

## Privacy

No data is sent to any third-party server. The only outbound requests go to the local train portal (`wifi.sncf` / `wifi.intercites.sncf` / `ouifi.sncf`) and the public `transport.data.gouv.fr` GTFS-RT feed. Apple Calendar access is strictly read-only and local.

## Support

Railbar is free and open source. If you find it useful on your train journeys, you can support its development on [Ko-fi](https://ko-fi.com/mosdevstudio).

## License

MIT — see [LICENSE](LICENSE).
