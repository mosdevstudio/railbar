import Foundation
import Observation

enum OfflineReason: Equatable, Sendable {
    case noWifiAndCalendarNotAuthorized
    case noWifiAndCalendarDenied
    case noWifiAndNoCalendarEvent
}

enum ConnectionState: Equatable {
    case searching
    case connected(TrainSnapshot)
    case offline(OfflineReason)
}

enum MenuBarDisplayStyle: String, CaseIterable, Identifiable {
    case speedAndETA
    case etaOnly
    case arrivalTime
    case speedOnly
    case speedAndPercent
    case compact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speedAndETA: return L10n.styleSpeedAndETA
        case .etaOnly: return L10n.styleETAOnly
        case .arrivalTime: return L10n.styleArrivalTime
        case .speedOnly: return L10n.styleSpeedOnly
        case .speedAndPercent: return L10n.styleSpeedAndPercent
        case .compact: return L10n.styleCompact
        }
    }
}

@MainActor
@Observable
final class TrainTracker {
    var state: ConnectionState = .searching
    var displayStyle: MenuBarDisplayStyle = UserDefaults.standard.string(forKey: "menuBarDisplayStyle")
        .flatMap(MenuBarDisplayStyle.init(rawValue:)) ?? .speedAndETA {
        didSet {
            UserDefaults.standard.set(displayStyle.rawValue, forKey: "menuBarDisplayStyle")
        }
    }
    var calendarSeat: CalendarSeatInfo?
    var calendarAccess: CalendarAccessState = .unknown
    var dossierTicket: TravelTicketInfo?
    var isLoadingDossier: Bool = false
    var dossierError: String?
    var personalOriginCode: String?
    var personalDestinationCode: String?
    var routePoints: [RouteCoordinate] = []
    var coverage: CoverageSummary?
    var destinationConnections: [StationDeparture] = []
    var onboardServices = OnboardServicesInfo()
    var tripStats = TripStats()
    var availableUpdate: AppUpdateInfo?
    var arrivalAlertEnabled: Bool = UserDefaults.standard.object(forKey: "arrivalAlertEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(arrivalAlertEnabled, forKey: "arrivalAlertEnabled")
            if arrivalAlertEnabled {
                notifier.requestPermissionIfNeeded()
            }
        }
    }
    var launchAtLoginEnabled: Bool = LaunchAtLogin.isEnabled
    var autoHideWhenIdle: Bool = UserDefaults.standard.bool(forKey: "autoHideWhenIdle") {
        didSet {
            UserDefaults.standard.set(autoHideWhenIdle, forKey: "autoHideWhenIdle")
            if !autoHideWhenIdle {
                temporarilyRevealed = false
            }
        }
    }
    var calendarLookahead: CalendarLookahead = UserDefaults.standard.string(forKey: "calendarLookahead")
        .flatMap(CalendarLookahead.init(rawValue:)) ?? .min30 {
        didSet {
            UserDefaults.standard.set(calendarLookahead.rawValue, forKey: "calendarLookahead")
            Task { await refreshNow() }
        }
    }
    var temporarilyRevealed: Bool = false
    var reverseConsistOrder: Bool = false
    var maxObservedCoach: Int = 0
    var isPopoverPresented: Bool = false
    var layoutPulse: Int = 0
    @ObservationIgnored var onDismissPanel: (() -> Void)?

    @ObservationIgnored private let client = SNCFPortalClient()
    @ObservationIgnored private let calendarReader = CalendarTicketReader()
    @ObservationIgnored private let realtimeFeed = SNCFRealtimeFeed()
    @ObservationIgnored private let notifier = ArrivalNotifier()
    @ObservationIgnored private let updateChecker = UpdateChecker()
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private var hasSyncedCalendarForTrain: String?
    @ObservationIgnored private var lastCalendarSyncStopIndex: Int?
    @ObservationIgnored private var lastKnownPortalKind: SNCFPortalKind?
    @ObservationIgnored private var lastKnownTrainLabel: String?
    @ObservationIgnored private var lastKnownStops: [TrainStop] = []
    @ObservationIgnored private var loadedGraphForTrain: String?
    @ObservationIgnored private var lastAuxFetchAt: Date?
    @ObservationIgnored private var lastTrainboardStation: String?
    @ObservationIgnored private let demoKind: SNCFPortalKind?
    @ObservationIgnored private let demoDoubleConsist: Bool
    @ObservationIgnored private var demoTick: Int = 0
    @ObservationIgnored private var isRefreshing: Bool = false

    var effectiveCoachNumber: Int? {
        calendarSeat?.coachNumber ?? dossierTicket?.coachNumber
    }

    var effectiveSeatNumber: String? {
        calendarSeat?.seatNumber ?? dossierTicket?.seatNumber
    }

    var effectiveTravelClass: String? {
        if let cls = calendarSeat?.travelClass ?? dossierTicket?.travelClass {
            return cls
        }
        if case .connected(let snapshot) = state {
            return snapshot.connectionClass
        }
        return nil
    }

    var hasCalendarOrDossierTicket: Bool {
        calendarSeat != nil || dossierTicket != nil
    }

    /// Always visible unless the user enables "Hide when no train is active" (re-launching the app reveals it).
    var shouldShowMenuBarItem: Bool {
        if !autoHideWhenIdle || temporarilyRevealed { return true }
        if case .connected = state { return true }
        return calendarAccess == .unknown
    }

    init(autoStart: Bool = true) {
        let demo = Self.parseDemoArgument()
        self.demoKind = demo.kind
        self.demoDoubleConsist = demo.isDouble
        if autoStart {
            startPolling()
            if demoKind == nil {
                Task { await checkForUpdates(force: false) }
            }
        }
    }

    private static func parseDemoArgument() -> (kind: SNCFPortalKind?, isDouble: Bool) {
        for arg in ProcessInfo.processInfo.arguments.dropFirst() {
            if arg == "--demo=tgv-um" || arg == "--demo=um" { return (.tgv, true) }
            if arg == "--demo" || arg == "--demo=tgv" { return (.tgv, false) }
            if arg == "--demo=intercites" { return (.intercites, false) }
            if arg == "--demo=ouigo" { return (.ouigo, false) }
        }
        return (nil, false)
    }

    var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.1.0"
    }

    func checkForUpdates(force: Bool) async {
        if let update = await updateChecker.checkIfNeeded(currentVersion: currentAppVersion, force: force) {
            availableUpdate = update
            layoutPulse += 1
        }
    }

    func toggleLaunchAtLogin() {
        let target = !launchAtLoginEnabled
        _ = LaunchAtLogin.setEnabled(target)
        launchAtLoginEnabled = LaunchAtLogin.isEnabled
    }

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshNow()
                let interval: Duration = switch self.state {
                case .connected(let s):
                    self.demoKind != nil ? .seconds(2) : (s.isLiveTelemetry ? .seconds(5) : .seconds(30))
                case .searching: .seconds(10)
                case .offline: .seconds(60)
                }
                try? await Task.sleep(for: interval)
            }
        }
    }

    func refreshNow() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        if let demoKind {
            applyDemoSnapshot(kind: demoKind)
            return
        }
        do {
            var snapshot = try await client.fetchSnapshot()
            if !snapshot.stops.isEmpty {
                lastKnownPortalKind = snapshot.portalKind
                lastKnownTrainLabel = snapshot.trainLabel
                lastKnownStops = snapshot.stops
                CachedRoute.save(
                    portalKind: snapshot.portalKind,
                    trainLabel: snapshot.trainLabel,
                    stops: snapshot.stops
                )
            } else if lastKnownPortalKind == snapshot.portalKind,
                      let cachedLabel = lastKnownTrainLabel,
                      !lastKnownStops.isEmpty {
                // Onboard router wiped `/train/details` after scheduled arrival during a severe delay:
                // keep the cached stops and combine them with live GPS + GTFS-RT delay.
                snapshot = snapshot.restoringCachedRoute(trainLabel: cachedLabel, stops: lastKnownStops)
            } else if let persisted = CachedRoute.load(for: snapshot.portalKind) {
                lastKnownPortalKind = snapshot.portalKind
                lastKnownTrainLabel = persisted.trainLabel
                lastKnownStops = persisted.stops
                snapshot = snapshot.restoringCachedRoute(trainLabel: persisted.trainLabel, stops: persisted.stops)
            } else {
                // Cold start after the onboard router already wiped `/train/details`:
                // enrich live GPS with Apple Calendar schedule + GTFS-RT delay.
                let (access, activeTrain) = await calendarReader.findActiveTrainWithoutWiFi(
                    lookahead: calendarLookahead,
                    postArrivalGraceSeconds: 3 * 3600
                )
                calendarAccess = access
                if let activeTrain {
                    if let seat = activeTrain.seatInfo { calendarSeat = seat }
                    var delayMin = 0
                    if let num = activeTrain.trainNumber,
                       let rt = await realtimeFeed.fetchDelay(forTrainNumber: num) {
                        delayMin = rt.delayMinutes
                    }
                    let calSnap = TrainSnapshot.fromCalendar(activeTrain, realtimeDelayMinutes: delayMin)
                    snapshot = snapshot.restoringCachedRoute(trainLabel: calSnap.trainLabel, stops: calSnap.stops)
                    if delayMin > 0 {
                        snapshot = snapshot.applyingRealtimeDelay(delayMin)
                    }
                }
            }
            if let trainNum = Self.extractTrainNumber(from: snapshot.trainLabel),
               let rt = await realtimeFeed.fetchDelay(forTrainNumber: trainNum),
               rt.delayMinutes > 0 {
                snapshot = snapshot.applyingRealtimeDelay(rt.delayMinutes)
            }
            state = .connected(snapshot)
            tripStats.record(snapshot: snapshot)

            if hasSyncedCalendarForTrain != snapshot.trainLabel {
                hasSyncedCalendarForTrain = snapshot.trainLabel
                lastCalendarSyncStopIndex = snapshot.nextStopIndex
                tripStats = TripStats()
                tripStats.record(snapshot: snapshot)
                maxObservedCoach = 0
                reverseConsistOrder = false
                notifier.reset()
                await syncCalendarSeat(for: snapshot)
            } else if lastCalendarSyncStopIndex != snapshot.nextStopIndex {
                // Re-evaluate split tickets on the same train when passing a station (e.g. seat/coach change)
                lastCalendarSyncStopIndex = snapshot.nextStopIndex
                await syncCalendarSeat(for: snapshot)
            }

            await refreshAuxiliaryDataIfNeeded(for: snapshot)
            checkArrivalAlert(for: snapshot)
        } catch {
            // Hybrid fallback: check Apple Calendar for an active train + live SNCF GTFS-RT delay
            let now = Date()
            let (access, activeTrain) = await calendarReader.findActiveTrainWithoutWiFi(
                now: now,
                lookahead: calendarLookahead,
                postArrivalGraceSeconds: 3 * 3600
            )
            calendarAccess = access
            if let activeTrain {
                var delayMin = 0
                if let num = activeTrain.trainNumber,
                   let rt = await realtimeFeed.fetchDelay(forTrainNumber: num) {
                    delayMin = rt.delayMinutes
                }
                let effectiveArrival = activeTrain.arrivalDate.addingTimeInterval(TimeInterval(max(45, delayMin + 15) * 60))
                if effectiveArrival >= now {
                    if let seat = activeTrain.seatInfo {
                        calendarSeat = seat
                    }
                    let offlineSnap = TrainSnapshot.fromCalendar(activeTrain, realtimeDelayMinutes: delayMin, now: now)
                    state = .connected(offlineSnap)
                    checkArrivalAlert(for: offlineSnap)
                } else {
                    state = .offline(.noWifiAndNoCalendarEvent)
                }
            } else {
                let reason: OfflineReason = switch access {
                case .unknown: .noWifiAndCalendarNotAuthorized
                case .denied: .noWifiAndCalendarDenied
                case .authorized: .noWifiAndNoCalendarEvent
                }
                state = .offline(reason)
            }
        }
    }

    func requestCalendarAccessAndRefresh() async {
        let dummy = TrainSnapshot(
            portalKind: .tgv,
            trainLabel: "",
            speedKmh: 0,
            altitudeMeters: nil,
            latitude: nil,
            longitude: nil,
            heading: nil,
            stops: [],
            nextStopIndex: nil,
            progressFraction: 0,
            remainingDistanceKm: nil,
            delayMinutes: 0,
            wifiActive: false,
            wifiQuality: nil,
            connectedDevices: nil,
            connectionClass: nil,
            isLiveTelemetry: false,
            updatedAt: Date()
        )
        let (access, _) = await calendarReader.requestAccessAndFindSeat(for: dummy)
        calendarAccess = access
        await refreshNow()
    }

    func lookupDossier(reference: String, lastName: String) async -> TravelTicketInfo? {
        isLoadingDossier = true
        dossierError = nil
        defer { isLoadingDossier = false }

        do {
            let info = try await client.fetchTicket(reference: reference, lastName: lastName)
            dossierTicket = info
            if let origin = info.originCode ?? info.originLabel {
                personalOriginCode = origin
            }
            if let dest = info.destinationCode ?? info.destinationLabel {
                personalDestinationCode = dest
            }
            layoutPulse += 1
            return info
        } catch {
            dossierError = L10n.dossierNotFound
            return nil
        }
    }

    func syncCalendarSeat(for snapshot: TrainSnapshot? = nil) async {
        let target: TrainSnapshot?
        if let snapshot {
            target = snapshot
        } else if case .connected(let current) = state {
            target = current
        } else {
            target = nil
        }
        guard let target else { return }

        let (access, seat) = await calendarReader.requestAccessAndFindSeat(for: target)
        calendarAccess = access
        if let seat {
            calendarSeat = seat
            if let origin = seat.originCode {
                personalOriginCode = origin
            }
            if let dest = seat.destinationCode {
                personalDestinationCode = dest
            }
            layoutPulse += 1
        }
    }

    var menuBarText: String? {
        guard case .connected(let snapshot) = state else { return nil }
        let metrics = snapshot.personalMetrics(
            originCode: personalOriginCode,
            destinationCode: personalDestinationCode
        ) ?? snapshot.globalMetrics

        let delaySuffix = metrics.delayMinutes > 0 ? " +\(metrics.delayMinutes)'" : ""

        switch displayStyle {
        case .compact:
            return nil
        case .etaOnly:
            if let remaining = metrics.remainingTime {
                return "\(Formatters.compactDuration(remaining))\(delaySuffix)"
            }
            return "\(metrics.progressPercent)%"
        case .arrivalTime:
            let arrivalDate = snapshot.stopIndex(matching: personalDestinationCode)
                .map { snapshot.stops[$0].effectiveDate }
                ?? snapshot.destination?.effectiveDate
            if let arrivalDate {
                return "\(Formatters.clock(arrivalDate))\(delaySuffix)"
            }
            return metrics.remainingTime.map { Formatters.compactDuration($0) }
        case .speedOnly:
            if snapshot.isLiveTelemetry {
                return "\(snapshot.speedKmh) km/h"
            }
            return metrics.remainingTime.map { Formatters.compactDuration($0) } ?? "\(metrics.progressPercent)%"
        case .speedAndPercent:
            if snapshot.isLiveTelemetry {
                return "\(snapshot.speedKmh) km/h · \(metrics.progressPercent)%"
            }
            return "\(metrics.progressPercent)%"
        case .speedAndETA:
            if snapshot.isLiveTelemetry {
                if let remaining = metrics.remainingTime {
                    return "\(snapshot.speedKmh) km/h · \(Formatters.compactDuration(remaining))"
                }
                return "\(snapshot.speedKmh) km/h"
            } else if let remaining = metrics.remainingTime {
                return "\(Formatters.compactDuration(remaining))\(delaySuffix)"
            }
            return "\(metrics.progressPercent)%"
        }
    }

    private static func extractTrainNumber(from label: String) -> String? {
        label.split(separator: " ")
            .last
            .map(String.init)
            .flatMap { $0.allSatisfy(\.isNumber) && !$0.isEmpty ? $0 : nil }
    }

    private func refreshAuxiliaryDataIfNeeded(for snapshot: TrainSnapshot) async {
        guard snapshot.isLiveTelemetry else { return }

        // 1. Load route polyline once per train
        if loadedGraphForTrain != snapshot.trainLabel {
            loadedGraphForTrain = snapshot.trainLabel
            routePoints = await client.fetchRouteGraph(portal: snapshot.portalKind)
        }

        // 2. Refresh Wi-Fi coverage & destination departures every 60 seconds (or when destination changes)
        let targetStationCode = personalDestinationCode ?? snapshot.destination?.code
        let needsAux = lastAuxFetchAt.map { Date().timeIntervalSince($0) >= 60 } ?? true
        let stationChanged = targetStationCode != lastTrainboardStation

        if needsAux || stationChanged {
            lastAuxFetchAt = Date()
            lastTrainboardStation = targetStationCode

            async let cov = client.fetchCoverage(
                portal: snapshot.portalKind,
                fallbackQuality: snapshot.wifiQuality
            )
            async let board: [StationDeparture] = {
                guard let code = targetStationCode else { return [] }
                return await client.fetchTrainboard(portal: snapshot.portalKind, stationCode: code)
            }()
            async let services = client.fetchOnboardServices(
                portal: snapshot.portalKind,
                destinationCode: targetStationCode
            )

            let (fetchedCov, fetchedBoard, fetchedServices) = await (cov, board, services)
            coverage = fetchedCov
            destinationConnections = fetchedBoard
            onboardServices = fetchedServices
            let observed = max(
                effectiveCoachNumber ?? 0,
                max(
                    fetchedServices.bar?.coachNumber ?? 0,
                    max(fetchedServices.trolley?.coachNumber ?? 0, fetchedServices.trolley?.nextCoachNumber ?? 0)
                )
            )
            if observed > maxObservedCoach {
                maxObservedCoach = observed
            }
        }
    }

    private func checkArrivalAlert(for snapshot: TrainSnapshot) {
        let metrics = snapshot.personalMetrics(
            originCode: personalOriginCode,
            destinationCode: personalDestinationCode
        ) ?? snapshot.globalMetrics

        notifier.checkAndNotify(
            enabled: arrivalAlertEnabled,
            trainLabel: snapshot.trainLabel,
            destinationLabel: metrics.destinationLabel,
            remainingSeconds: metrics.remainingTime
        )
        notifier.checkAndNotifyG30(
            enabled: arrivalAlertEnabled,
            trainLabel: snapshot.trainLabel,
            destinationLabel: metrics.destinationLabel,
            delayMinutes: metrics.delayMinutes
        )
    }

    // MARK: - CLI Demo Mode (--demo / --demo=intercites / --demo=ouigo)

    private func applyDemoSnapshot(kind: SNCFPortalKind) {
        demoTick += 1
        let now = Date()
        let cal = Calendar.current
        func t(_ minutesOffset: Int) -> Date {
            cal.date(byAdding: .minute, value: minutesOffset, to: now)!
        }

        let isIntercites = (kind == .intercites)
        let baseSpeed = isIntercites ? 156 : 296
        let liveSpeed = baseSpeed + Int((sin(Double(demoTick) * 0.45) * 6).rounded())

        let stops: [TrainStop]
        let trainNumber: String
        let originCode: String
        let destCode: String
        let route: [RouteCoordinate]

        if isIntercites {
            trainNumber = "4665"
            originCode = "FRBOJ"
            destCode = "FRXYT"
            stops = [
                TrainStop(code: "FRBOJ", label: "Bordeaux Saint-Jean", theoricDate: t(-52), realDate: t(-52),
                          latitude: 44.8258, longitude: -0.5567,
                          progress: StopProgress(progressPercentage: 72, traveledDistance: 118_000, remainingDistance: 46_000)),
                TrainStop(code: "FRAGF", label: "Agen", theoricDate: t(18), realDate: t(23), isDelayed: true, delayMinutes: 5,
                          latitude: 44.2079, longitude: 0.6208,
                          progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 68_000),
                          dwellMinutes: 3),
                TrainStop(code: "FRXYT", label: "Toulouse Matabiau", theoricDate: t(89), realDate: t(94), isDelayed: true, delayMinutes: 5,
                          latitude: 43.6111, longitude: 1.4536,
                          progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 404_000),
                          dwellMinutes: 6),
                TrainStop(code: "FRMSC", label: "Marseille Saint-Charles", theoricDate: t(285), realDate: t(290), isDelayed: true, delayMinutes: 5,
                          latitude: 43.3027, longitude: 5.3806,
                          progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 0))
            ]
            route = stops.compactMap { s in
                guard let lat = s.latitude, let lon = s.longitude else { return nil }
                return RouteCoordinate(latitude: lat, longitude: lon)
            }
        } else {
            trainNumber = kind == .ouigo ? "7812" : "6115"
            originCode = "FRPLY"
            destCode = "FRAVG"
            stops = [
                TrainStop(code: "FRPLY", label: "Paris Gare de Lyon", theoricDate: t(-78), realDate: t(-78),
                          latitude: 48.8448, longitude: 2.3735,
                          progress: StopProgress(progressPercentage: 75, traveledDistance: 427_000, remainingDistance: 142_000)),
                TrainStop(code: "FRLPD", label: "Lyon Part-Dieu", theoricDate: t(38), realDate: t(38),
                          latitude: 45.7606, longitude: 4.8594,
                          progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 218_000),
                          dwellMinutes: 4),
                TrainStop(code: "FRAVG", label: "Avignon TGV", theoricDate: t(102), realDate: t(102),
                          latitude: 43.9219, longitude: 4.7861,
                          progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 96_000),
                          dwellMinutes: 3),
                TrainStop(code: "FRMSC", label: "Marseille Saint-Charles", theoricDate: t(138), realDate: t(138),
                          latitude: 43.3027, longitude: 5.3806,
                          progress: StopProgress(progressPercentage: 0, traveledDistance: 0, remainingDistance: 0))
            ]
            route = [
                RouteCoordinate(latitude: 48.8443, longitude: 2.3744), // Paris Gare de Lyon
                RouteCoordinate(latitude: 48.20, longitude: 3.10),     // Sens
                RouteCoordinate(latitude: 47.42, longitude: 3.85),     // Morvan
                RouteCoordinate(latitude: 46.79, longitude: 4.44),     // Le Creusot TGV
                RouteCoordinate(latitude: 46.28, longitude: 4.78),     // Mâcon-Loché TGV
                RouteCoordinate(latitude: 45.7606, longitude: 4.8594), // Lyon Part-Dieu
                RouteCoordinate(latitude: 44.99, longitude: 4.98),     // Valence TGV
                RouteCoordinate(latitude: 43.9219, longitude: 4.7861), // Avignon TGV
                RouteCoordinate(latitude: 43.3027, longitude: 5.3806)  // Marseille Saint-Charles
            ]
        }

        let details = TrainDetailsResponse(number: trainNumber, carrier: kind.rawValue, stops: stops)
        let gps = TrainGPSResponse(
            success: true, fix: 3, timestamp: FlexibleDouble(now.timeIntervalSince1970),
            latitude: FlexibleDouble(isIntercites ? 44.35 : 46.79),
            longitude: FlexibleDouble(isIntercites ? 0.25 : 4.44),
            altitude: FlexibleDouble(isIntercites ? 48 : 214),
            speed: FlexibleDouble(Double(liveSpeed) / 3.6),
            heading: FlexibleDouble(160)
        )
        let demoClass: String? = switch kind {
        case .tgv: "1"
        case .intercites: "2"
        case .ouigo: nil
        }
        let conn = ConnectionStatusResponse(
            active: true, grant: true, travelClass: demoClass,
            statusCode: 200, statusDescription: nil, grantedBandwidth: nil, remainingData: nil, consumedData: nil
        )
        let stats = ConnectionStatisticsResponse(quality: isIntercites ? 3 : 5, devices: isIntercites ? 29 : 84)
        let snap = TrainSnapshot.build(gps: gps, details: details, connection: conn, statistics: stats, portalKind: kind, now: now)

        state = .connected(snap)
        calendarAccess = .authorized
        calendarSeat = CalendarSeatInfo(
            coachNumber: demoDoubleConsist ? 12 : 2,
            seatNumber: isIntercites ? "44" : "62",
            travelClass: demoClass,
            originCode: originCode,
            destinationCode: destCode,
            eventTitle: nil
        )
        if personalOriginCode == nil { personalOriginCode = originCode }
        if personalDestinationCode == nil { personalDestinationCode = destCode }
        routePoints = route
        coverage = isIntercites
            ? CoverageSummary(upcomingLevels: [4, 4, 3, 1, 1, 3, 4, 5, 4, 4, 3, 4], nextWeakZoneMinutes: 6)
            : CoverageSummary(upcomingLevels: [5, 5, 4, 5, 5, 4, 4, 5, 5, 4, 5, 5], nextWeakZoneMinutes: nil)
        let isTGV = (kind == .tgv)
        onboardServices = OnboardServicesInfo(
            bar: isTGV ? BarAttendanceInfo(level: .low, waitingMinutes: 2, coachNumber: demoDoubleConsist ? 14 : 4) : nil,
            barMenu: isTGV ? [
                BarMenuItem(id: "m1", name: "Expresso Illy", priceEur: 3.10, available: true, category: "Boissons"),
                BarMenuItem(id: "m2", name: "Croque-Monsieur", priceEur: 6.90, available: true, category: "Chaud"),
                BarMenuItem(id: "m3", name: "Formule Bistro", priceEur: 12.50, available: true, category: "Menus"),
                BarMenuItem(id: "m4", name: "Sandwich Jambon-Beurre", priceEur: 5.80, available: false, category: "Froid"),
                BarMenuItem(id: "m5", name: "Eau minérale 50 cl", priceEur: 2.90, available: true, category: "Boissons")
            ] : [],
            trolley: isIntercites ? FoodTrolleyInfo(coachNumber: ((demoTick / 3) % 6) + 1, direction: "forward") : nil,
            weather: DestinationWeather(temperatureC: isIntercites ? 14 : 17, symbolName: isIntercites ? "cloud.sun.fill" : "sun.max.fill"),
            nearbyPOI: NearbyPOI(
                name: isIntercites ? "Canal de Garonne" : "Vallée du Rhône",
                category: "landscape",
                latitude: isIntercites ? 44.32 : 46.78,
                longitude: isIntercites ? 0.18 : 4.55
            )
        )
        destinationConnections = isIntercites
            ? [
                StationDeparture(id: "d1", trainLabel: "TER 87102", destination: "Albi-Ville", scheduledTime: "18:52", delayMinutes: 0, platform: "B"),
                StationDeparture(id: "d2", trainLabel: "TER 87214", destination: "Carcassonne", scheduledTime: "19:08", delayMinutes: 5, platform: "4"),
                StationDeparture(id: "d3", trainLabel: "TGV 8516", destination: "Paris Montparnasse", scheduledTime: "19:21", delayMinutes: 0, platform: "1")
            ]
            : [
                StationDeparture(id: "d1", trainLabel: "TER 88012", destination: "Avignon Centre", scheduledTime: "17:04", delayMinutes: 0, platform: "A"),
                StationDeparture(id: "d2", trainLabel: "TGV 6192", destination: "Montpellier Sud", scheduledTime: "17:18", delayMinutes: 0, platform: "3")
            ]
        tripStats.record(snapshot: snap)
    }
}

enum Formatters {
    private static let clockStyle = Date.VerbatimFormatStyle(
        format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
        timeZone: .current,
        calendar: .current
    )

    static func clock(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(clockStyle)
    }

    static func compactDuration(_ interval: TimeInterval) -> String {
        let totalMinutes = max(0, Int((interval / 60).rounded()))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return String(format: "%dh%02d", hours, minutes)
        }
        return "\(minutes) min"
    }
}
