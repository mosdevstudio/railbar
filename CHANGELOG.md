# Changelog

All notable changes to Railbar are documented in this file.

## [1.6.2] - 2026-12-28

### Fixed
- Kept trains visible during severe delays past scheduled arrival (persisting route stops across onboard router resets and extending the Calendar delay grace window).

## [1.6.1] - 2026-12-28

### Fixed
- Fixed active station highlight while stopped at the platform so the next stop is only highlighted after departure.

## [1.6.1] - 2026-12-28

### Fixed
- Fixed active station highlight while stopped at the platform so the next stop is only highlighted after departure.

## [1.6.0] - 2026-12-28

### Added
- **Delay compensation (G30)**: notifies from `+30 min` delay and shows an in-popover banner with the refund tier (`25%` / `50%` / `75%`) to copy trip details and open the SNCF claim portal in one click.
- **Station dwell durations**: shows how long the train stops at each intermediate station (`⏸ X'`), along with delayed-stop badges on passed stops.
- **Live GPS timeline dot**: displays a glowing white dot moving smoothly along the stops timeline based on live GPS position.
- **Window-side POI indicator**: displays `← LEFT` / `RIGHT →` (`← GAUCHE` / `DROITE →`) next to nearby landmarks in the *Stats* tab.

### Improved
- **GPS-based next-stop tracking & Calendar matching**: relies on live GPS position over lagging onboard router clocks, and matches Apple Calendar tickets to the active route segment during delays.
- **Stability, security & UI polish**: hardened onboard portal requests, smoother popover resizing without visual jumps, cleaner missing-Calendar button, and Reduce Motion support.

## [1.5.1] - 2026-12-25

### Improved
- Reorganized the bottom drawer into a clean 3-tab max layout: **Stops** (with destination departures inline when published by the portal), dedicated **Menu** tab (bar waiting time / Intercités trolley position + full scrollable food catalog, hidden on OUIGO & off-Wi-Fi), and **Stats** (telemetry grid + nearby landmarks).

### Fixed
- Fixed GTFS-RT delay merging when a train appears in multiple feed entities or when a later stop forecasts recovery to `0 min` (now keeps the maximum active delay across matching entities/stops and increases timeout for onboard Wi-Fi).

## [1.5.0] - 2026-12-25

### Improved
- **Standard SNCF coach counts**: automatically renders 10 coaches on Corail / Oxygène Intercités lines (`46xx`, `47xx`, `36xx`, `37xx`, `57xx`, `59xx`), 6 on Coradia Liner (`38xx`, `44xx`, `45xx`, `16xx`, `17xx`), and 8 (or `2×8` UM) on TGV INOUI & OUIGO, keeping the highest observed coach count per journey.
- **Coach 1 leading by default + 1-click flip (`⇄`)**: coach `1` now sits at the front in the direction of travel by default, with a discreet `⇄` button next to `3D | Map` to flip consist orientation (`1 → N` / `N → 1`) while automatically aligning the `CHARIOT → / ← CHARIOT` arrow.

### Fixed
- Fixed live SNCF destination weather parsing (`current.temperature.current` nested object + OpenWeatherMap `weatherId`/`weatherIcon` codes on `/router/api/weather/{code}`).
- Fixed GeoJSON `FeatureCollection` Wi-Fi coverage parsing on `/router/api/train/coverage` and added live Intercités food catalog (`/router/api/food/catalog`) directly expandable under the *Food trolley* card.

## [1.4.0] - 2026-12-25

### Added
- Additional persisted menu bar display styles: *Remaining time only*, *Arrival time*, and *Speed only* (in addition to *Speed & remaining time*, *Speed & %*, and *Icon only*).
- Configurable Apple Calendar lookahead window (*Show train before departure*: 30 min, 1h, 2h, 4h, or *Same day*).
- Directional indicator on the 3D Intercités food trolley badge (`CHARIOT →` / `← CHARIOT`).

### Fixed
- Fixed an infinite recursion freeze when toggling *Launch at login* (`@Observable` self-assignment inside `didSet`).
- Fixed live Intercités food trolley parsing (`current` / `next` JSON keys on `wifi.intercites.sncf/router/api/food/trolley/position`) and display of direction (`Coach 8 → 9`).

## [1.3.0] - 2026-12-24

### Added
- **Optional menu bar auto-hide**: new *Hide when no train is active* toggle in Settings (visible by default with an outline train icon when idle so first-time users always see the app immediately).
- **Re-open reveal**: re-launching Railbar from Spotlight or Applications while auto-hidden immediately reveals the menu bar icon and opens the panel.

## [1.2.0] - 2026-12-24

### Added
- **Coupled double TGV 3D view (Unité Multiple)**: automatically renders two 8-coach TGV sets coupled nose-to-nose with a central Scharfenberg coupler whenever coach `11–18` is detected (bar car automatically placed in coach `14` on the second set or `4` on the first).
- **Clear 3D coach badges**: floating `YOU` / `VOUS` pill above the seat arrow, distinct amber-gold `BAR` badge (TGV INOUI), and emerald `TROLLEY` / `CHARIOT` badge (Intercités) with automatic vertical anti-overlap as the trolley moves through the train.
- **Expandable Bar menu & stock availability**: reads onboard bar catalog (`bar/menu` / `bar/products`) on TGV INOUI and displays available count, prices, and sold-out indicators inside the Stats tab.
- **Custom monochrome menu bar icon**: dedicated vector template icon matching Railbar's high-speed train silhouette (solid when a train is active, outline when idle).
- **Travel class pill badge**: displays `1st cl.` / `2nd cl.` as a dedicated capsule badge next to coach and seat (hidden on single-class OUIGO trains).
- **Bug report & feature request workflow**: structured GitHub Issue templates (`.github/ISSUE_TEMPLATE/`) and a direct *Report a bug / Suggestion…* action in the app settings menu.

### Improved
- **Offline live France rail map**: added Metropolitan France & Corsica coastline silhouette on an opaque dark backdrop, non-overlapping city labels, live GPS coordinates readout, and exact traveled-path trimming so the glowing line always stays flush on the rail corridor.
- **Zero-bounce tab switching**: locked the bottom Stops / Connections / Stats drawer to a fixed scrollable height so switching tabs never resizes or bounces the popover.
- **Reliable `3D | Map` toggle**: moved the mode switcher below the SceneKit viewport so 3D rotation gestures never intercept clicks on the map button.
- **Terminus click behavior**: clicking the final stop switches cleanly to *Full route* without clearing your personal stop or hiding the *My trip / Full route* toggle.
- **OUIGO accuracy**: stopped querying bar endpoints on OUIGO portals and removed class/bar assumptions for OUIGO trains.

## [1.1.0] - 2026-12-24

### Added
- **Offline live rail map** (`3D | Map` toggle) using `/train/graph` GeoJSON or station coordinates.
- **Wi-Fi coverage radar** with upcoming weak-signal warning (`/train/coverage`).
- **Onboard services**: bar car attendance (`/bar/attendance`), Intercités food trolley position (`/food/trolley/position`), destination weather (`/weather/{code}`), and nearby landmarks (`/poi`).
- **3-tab drawer**: Stops timeline, destination trainboard connections (`/information/trainboard/{code}`), and live trip stats (max speed, average speed, altitude, connected devices).
- **Notifications & system integration**: 10-minute arrival alert (`UNUserNotificationCenter`), Launch at Login (`SMAppService`), automatic GitHub Releases update check, and Homebrew Cask (`Casks/railbar.rb`).

## [1.0.0] - 2026-12-23

### Added
- Initial public release of Railbar for macOS 14+ (Universal `arm64` + `x86_64`, zero external dependencies).
- Real-time SNCF onboard Wi-Fi tracking (`wifi.sncf`, `wifi.intercites.sncf`, `ouifi.sncf`) with VPN-safe local DNS fallback on `en0`.
- Off-Wi-Fi hybrid mode using Apple Calendar (`EventKit`) and public SNCF GTFS-RT Protobuf live delays (`transport.data.gouv.fr`).
- Interactive real-scale 3D SceneKit train models (TGV Euroduplex, OUIGO Duplex, Intercités Coradia Liner).
- Automatic French / English localization following macOS system language.
