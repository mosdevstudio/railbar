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
    case speedAndPercent
    case compact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speedAndETA: return L10n.styleSpeedAndETA
        case .speedAndPercent: return L10n.styleSpeedAndPercent
        case .compact: return L10n.styleCompact
        }
    }
}

@MainActor
@Observable
final class TrainTracker {
    var state: ConnectionState = .searching
    var displayStyle: MenuBarDisplayStyle = .speedAndETA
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
    var launchAtLoginEnabled: Bool = LaunchAtLogin.isEnabled {
        didSet {
            _ = LaunchAtLogin.setEnabled(launchAtLoginEnabled)
            launchAtLoginEnabled = LaunchAtLogin.isEnabled
        }
    }
    var isPopoverPresented: Bool = false
    var layoutPulse: Int = 0

    private let client = SNCFPortalClient()
    private let calendarReader = CalendarTicketReader()
    private let realtimeFeed = SNCFRealtimeFeed()
    private let notifier = ArrivalNotifier()
    private let updateChecker = UpdateChecker()
    private var pollingTask: Task<Void, Never>?
    private var hasSyncedCalendarForTrain: String?
    private var loadedGraphForTrain: String?
    private var lastAuxFetchAt: Date?
    private var lastTrainboardStation: String?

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

    /// Show the menu bar item only when a train is active (or while awaiting initial Calendar permission).
    var shouldShowMenuBarItem: Bool {
        if case .connected = state { return true }
        return calendarAccess == .unknown
    }

    init(autoStart: Bool = true) {
        if autoStart {
            startPolling()
            Task { await checkForUpdates(force: false) }
        }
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

    func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshNow()
                let interval: Duration = switch self.state {
                case .connected(let s): s.isLiveTelemetry ? .seconds(5) : .seconds(30)
                case .searching: .seconds(10)
                case .offline: .seconds(60)
                }
                try? await Task.sleep(for: interval)
            }
        }
    }

    func refreshNow() async {
        do {
            var snapshot = try await client.fetchSnapshot()
            if let trainNum = Self.extractTrainNumber(from: snapshot.trainLabel),
               let rt = await realtimeFeed.fetchDelay(forTrainNumber: trainNum),
               rt.delayMinutes > 0 {
                snapshot = snapshot.applyingRealtimeDelay(rt.delayMinutes)
            }
            state = .connected(snapshot)
            tripStats.record(snapshot: snapshot)

            if hasSyncedCalendarForTrain != snapshot.trainLabel {
                hasSyncedCalendarForTrain = snapshot.trainLabel
                tripStats = TripStats()
                tripStats.record(snapshot: snapshot)
                notifier.reset()
                await syncCalendarSeat(for: snapshot)
            }

            await refreshAuxiliaryDataIfNeeded(for: snapshot)
            checkArrivalAlert(for: snapshot)
        } catch {
            // Hybrid fallback: check Apple Calendar for an active train + live SNCF GTFS-RT delay
            let (access, activeTrain) = await calendarReader.findActiveTrainWithoutWiFi()
            calendarAccess = access
            if let activeTrain {
                if let seat = activeTrain.seatInfo {
                    calendarSeat = seat
                }
                var delayMin = 0
                if let num = activeTrain.trainNumber,
                   let rt = await realtimeFeed.fetchDelay(forTrainNumber: num) {
                    delayMin = rt.delayMinutes
                }
                let offlineSnap = TrainSnapshot.fromCalendar(activeTrain, realtimeDelayMinutes: delayMin)
                state = .connected(offlineSnap)
                checkArrivalAlert(for: offlineSnap)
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

        switch displayStyle {
        case .compact:
            return nil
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
                let delaySuffix = metrics.delayMinutes > 0 ? " +\(metrics.delayMinutes)'" : ""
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
    }
}

enum Formatters {
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    static func clock(_ date: Date?) -> String {
        guard let date else { return "—" }
        return timeFormatter.string(from: date)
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
