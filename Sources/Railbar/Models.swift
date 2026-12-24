import Foundation

// MARK: - Flexible Numeric Decoding

/// Decodes numbers that SNCF portals return either as JSON numbers (TGV) or JSON strings (Intercités).
struct FlexibleDouble: Codable, Sendable, Equatable {
    let value: Double

    init(_ value: Double) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            self.value = number
        } else if let str = try? container.decode(String.self), let parsed = Double(str) {
            self.value = parsed
        } else {
            throw DecodingError.typeMismatch(
                Double.self,
                .init(codingPath: decoder.codingPath, debugDescription: "Expected Double or numeric String")
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

// MARK: - Raw API Responses

struct TrainGPSResponse: Codable, Sendable, Equatable {
    let success: Bool?
    let fix: Int?
    let timestamp: FlexibleDouble?
    let latitude: FlexibleDouble?
    let longitude: FlexibleDouble?
    let altitude: FlexibleDouble?
    let speed: FlexibleDouble? // m/s on SNCF router
    let heading: FlexibleDouble?

    var speedKmh: Int {
        guard let raw = speed?.value, raw.isFinite, raw >= 0 else { return 0 }
        return Int((raw * 3.6).rounded())
    }

    var altitudeValue: Double? { altitude?.value }
}

struct ConnectionStatusResponse: Codable, Sendable, Equatable {
    let active: Bool?
    let grant: Bool?
    let travelClass: String?
    let statusCode: Int?
    let statusDescription: String?
    let grantedBandwidth: Int?
    let remainingData: Int?
    let consumedData: Int?

    var isOnline: Bool {
        active ?? grant ?? false
    }

    enum CodingKeys: String, CodingKey {
        case active
        case grant
        case travelClass = "class"
        case statusCode = "status_code"
        case statusDescription = "status_description"
        case grantedBandwidth = "granted_bandwidth"
        case remainingData = "remaining_data"
        case consumedData = "consumed_data"
    }
}

struct TrainDetailsResponse: Decodable, Sendable, Equatable {
    let number: String?
    let carrier: String?
    let stops: [TrainStop]

    private enum CodingKeys: String, CodingKey {
        case number
        case trainNumber
        case carrier
        case stops
        case stopList
    }

    private struct StopListWrapper: Decodable {
        let stops: [TrainStop]?
    }

    init(number: String?, carrier: String?, stops: [TrainStop]) {
        self.number = number
        self.carrier = carrier
        self.stops = stops
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let num = try container.decodeIfPresent(String.self, forKey: .number)
            ?? container.decodeIfPresent(String.self, forKey: .trainNumber)
        self.number = num
        self.carrier = try container.decodeIfPresent(String.self, forKey: .carrier)

        if let directStops = try container.decodeIfPresent([TrainStop].self, forKey: .stops) {
            self.stops = directStops
        } else if let nested = try container.decodeIfPresent(StopListWrapper.self, forKey: .stopList),
                  let nestedStops = nested.stops {
            self.stops = nestedStops
        } else {
            self.stops = []
        }
    }
}

struct TrainStop: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let code: String
    let label: String
    let theoricDate: Date?
    let realDate: Date?
    let isDelayed: Bool
    let delayMinutes: Int
    let isRemoved: Bool
    let progress: StopProgress?

    private enum CodingKeys: String, CodingKey {
        case code
        case label
        case name
        case theoricDate
        case realDate
        case isDelayed
        case delay
        case isRemoved
        case progress
        case arrival
        case departure
    }

    private struct TimeSlot: Decodable {
        let date: String?
        let realDate: String?
        let realtimeDate: String?
    }

    init(
        code: String,
        label: String,
        theoricDate: Date?,
        realDate: Date?,
        isDelayed: Bool = false,
        delayMinutes: Int = 0,
        isRemoved: Bool = false,
        progress: StopProgress? = nil
    ) {
        self.id = "\(code)-\(label)"
        self.code = code
        self.label = label
        self.theoricDate = theoricDate
        self.realDate = realDate
        self.isDelayed = isDelayed
        self.delayMinutes = delayMinutes
        self.isRemoved = isRemoved
        self.progress = progress
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let code = try c.decodeIfPresent(String.self, forKey: .code) ?? UUID().uuidString
        let label = try c.decodeIfPresent(String.self, forKey: .label)
            ?? c.decodeIfPresent(String.self, forKey: .name)
            ?? code

        self.code = code
        self.label = label
        self.id = "\(code)-\(label)"

        let arrival = try c.decodeIfPresent(TimeSlot.self, forKey: .arrival)
        let departure = try c.decodeIfPresent(TimeSlot.self, forKey: .departure)

        let rawTheoric = try c.decodeIfPresent(String.self, forKey: .theoricDate)
            ?? arrival?.date
            ?? departure?.date
        let rawReal = try c.decodeIfPresent(String.self, forKey: .realDate)
            ?? arrival?.realtimeDate
            ?? arrival?.realDate
            ?? departure?.realtimeDate
            ?? departure?.realDate

        self.theoricDate = Self.parseISO8601(rawTheoric)
        self.realDate = Self.parseISO8601(rawReal) ?? self.theoricDate

        let explicitDelay = try c.decodeIfPresent(Int.self, forKey: .delay)
        if let explicitDelay {
            self.delayMinutes = explicitDelay
        } else if let theoric = self.theoricDate, let real = self.realDate {
            self.delayMinutes = max(0, Int((real.timeIntervalSince(theoric) / 60).rounded()))
        } else {
            self.delayMinutes = 0
        }

        self.isDelayed = (try c.decodeIfPresent(Bool.self, forKey: .isDelayed)) ?? (self.delayMinutes > 0)
        self.isRemoved = (try c.decodeIfPresent(Bool.self, forKey: .isRemoved)) ?? false
        self.progress = try c.decodeIfPresent(StopProgress.self, forKey: .progress)
    }

    var effectiveDate: Date? { realDate ?? theoricDate }

    private static func parseISO8601(_ string: String?) -> Date? {
        guard let string else { return nil }
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) { return date }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }
}

struct StopProgress: Codable, Sendable, Equatable {
    let progressPercentage: Double?
    let traveledDistance: Double? // meters
    let remainingDistance: Double? // meters
}

// MARK: - Portal Kind

enum SNCFPortalKind: String, Sendable, Equatable {
    case tgv = "TGV INOUI"
    case ouigo = "OUIGO"
    case intercites = "Intercités"

    var host: String {
        switch self {
        case .tgv: return "wifi.sncf"
        case .ouigo: return "ouifi.sncf"
        case .intercites: return "wifi.intercites.sncf"
        }
    }
}

struct TravelTicketInfo: Sendable, Equatable {
    let reference: String
    let coachNumber: Int?
    let seatNumber: String?
    let travelClass: String?
    let originCode: String?
    let originLabel: String?
    let destinationCode: String?
    let destinationLabel: String?

    /// Resilient parser for `/router/api/connection/activate` responses across TGV, OUIGO & Intercités portals.
    static func parse(from data: Data, reference: String) -> TravelTicketInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let ok = root["ok"] as? Bool, !ok { return nil }
        if root["error"] != nil && root["travel"] == nil && root["grantId"] == nil { return nil }

        let travelContainer = (root["travel"] as? [String: Any]) ?? root
        let payload = (travelContainer["data"] as? [String: Any]) ?? travelContainer
        let searchDicts = [payload, travelContainer, root]

        let coachRaw = firstString(in: searchDicts, keys: ["coachNumber", "coach", "carNumber", "car", "voiture", "coachId"])
            ?? nestedField(in: searchDicts, containerKeys: ["seat", "placement", "allocation"], fieldKeys: ["coach", "coachNumber", "car", "voiture"])
        let coachInt = coachRaw.flatMap { Int($0.filter(\.isNumber)) }

        let seat = firstString(in: searchDicts, keys: ["seatNumber", "seat", "place", "seatId"])
            ?? nestedField(in: searchDicts, containerKeys: ["seat", "placement", "allocation"], fieldKeys: ["number", "seatNumber", "place"])

        let travelClass = firstString(in: searchDicts, keys: ["travelClass", "class", "classe"])

        let originCode = nestedField(in: searchDicts, containerKeys: ["origin", "departureStation"], fieldKeys: ["code", "uic"])
            ?? firstString(in: searchDicts, keys: ["originCode", "originStationCode", "departureCode"])
        let originLabel = nestedField(in: searchDicts, containerKeys: ["origin", "departureStation"], fieldKeys: ["label", "name"])
            ?? firstString(in: searchDicts, keys: ["originLabel", "originStationName", "travel_origin"])

        let destCode = nestedField(in: searchDicts, containerKeys: ["destination", "arrivalStation"], fieldKeys: ["code", "uic"])
            ?? firstString(in: searchDicts, keys: ["destinationCode", "destinationStationCode", "arrivalCode"])
        let destLabel = nestedField(in: searchDicts, containerKeys: ["destination", "arrivalStation"], fieldKeys: ["label", "name"])
            ?? firstString(in: searchDicts, keys: ["destinationLabel", "destinationStationName", "travel_destination"])

        guard root["grantId"] != nil || root["travel"] != nil || coachInt != nil || seat != nil || destCode != nil else {
            return nil
        }

        return TravelTicketInfo(
            reference: reference.uppercased(),
            coachNumber: coachInt,
            seatNumber: seat,
            travelClass: travelClass,
            originCode: originCode,
            originLabel: originLabel,
            destinationCode: destCode,
            destinationLabel: destLabel
        )
    }

    private static func nestedField(in dicts: [[String: Any]], containerKeys: [String], fieldKeys: [String]) -> String? {
        for dict in dicts {
            for cKey in containerKeys {
                if let sub = dict[cKey] as? [String: Any],
                   let found = firstString(in: [sub], keys: fieldKeys) {
                    return found
                }
            }
        }
        return nil
    }

    private static func firstString(in dicts: [[String: Any]], keys: [String]) -> String? {
        for dict in dicts {
            for key in keys {
                if let value = dict[key] {
                    if let str = value as? String, !str.trimmingCharacters(in: .whitespaces).isEmpty {
                        return str.trimmingCharacters(in: .whitespaces)
                    }
                    if let num = value as? NSNumber {
                        return num.stringValue
                    }
                }
            }
        }
        return nil
    }
}

struct JourneyMetrics: Sendable, Equatable {
    let originLabel: String
    let destinationLabel: String
    let progressFraction: Double
    let remainingTime: TimeInterval?
    let remainingDistanceKm: Int?
    let delayMinutes: Int

    var progressPercent: Int {
        Int((min(max(progressFraction, 0), 1) * 100).rounded())
    }
}

// MARK: - Presentation Snapshot

struct TrainSnapshot: Sendable, Equatable {
    let portalKind: SNCFPortalKind
    let trainLabel: String
    let speedKmh: Int
    let altitudeMeters: Int?
    let stops: [TrainStop]
    let nextStopIndex: Int?
    let progressFraction: Double // 0.0 ... 1.0
    let remainingDistanceKm: Int?
    let delayMinutes: Int
    let wifiActive: Bool?
    let connectionClass: String?
    let isLiveTelemetry: Bool
    let updatedAt: Date

    var origin: TrainStop? { stops.first }
    var destination: TrainStop? { stops.last }
    var nextStop: TrainStop? {
        guard let idx = nextStopIndex, stops.indices.contains(idx) else { return nil }
        return stops[idx]
    }

    var progressPercent: Int {
        Int((min(max(progressFraction, 0), 1) * 100).rounded())
    }

    var remainingTimeToDestination: TimeInterval? {
        guard let arrival = destination?.effectiveDate else { return nil }
        return max(0, arrival.timeIntervalSince(updatedAt))
    }

    var remainingTimeToNextStop: TimeInterval? {
        guard let next = nextStop?.effectiveDate else { return nil }
        return max(0, next.timeIntervalSince(updatedAt))
    }

    var globalMetrics: JourneyMetrics {
        JourneyMetrics(
            originLabel: origin?.label ?? L10n.departure,
            destinationLabel: destination?.label ?? L10n.arrival,
            progressFraction: progressFraction,
            remainingTime: remainingTimeToDestination,
            remainingDistanceKm: remainingDistanceKm,
            delayMinutes: delayMinutes
        )
    }

    /// Computes metrics restricted to the passenger's personal leg (origin -> destination stop).
    func personalMetrics(originCode: String? = nil, destinationCode: String?) -> JourneyMetrics? {
        guard !stops.isEmpty,
              let destIdx = stopIndex(matching: destinationCode),
              destIdx > 0 else {
            return nil
        }

        let startIdx = min(stopIndex(matching: originCode) ?? 0, destIdx - 1)
        let originStop = stops[startIdx]
        let destStop = stops[destIdx]

        // Segment progress on SNCF portals is attached to the departing stop of each leg (startIdx ..< destIdx)
        let legStops = stops[startIdx..<destIdx]
        let traveled = legStops.compactMap { $0.progress?.traveledDistance }.reduce(0, +)
        let remaining = legStops.compactMap { $0.progress?.remainingDistance }.reduce(0, +)
        let totalDist = traveled + remaining

        let fraction: Double
        if totalDist > 0 {
            fraction = min(max(traveled / totalDist, 0), 1)
        } else if let start = originStop.effectiveDate,
                  let end = destStop.effectiveDate,
                  end > start {
            fraction = min(max(updatedAt.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
        } else {
            fraction = 0
        }

        let remainingTime = destStop.effectiveDate.map { max(0, $0.timeIntervalSince(updatedAt)) }
        let remainingKm = remaining > 0 ? Int((remaining / 1000.0).rounded()) : nil

        return JourneyMetrics(
            originLabel: originStop.label,
            destinationLabel: destStop.label,
            progressFraction: fraction,
            remainingTime: remainingTime,
            remainingDistanceKm: remainingKm,
            delayMinutes: destStop.delayMinutes
        )
    }

    func stopIndex(matching query: String?) -> Int? {
        guard let raw = query?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let normalized = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        if let exactCode = stops.firstIndex(where: { $0.code.caseInsensitiveCompare(raw) == .orderedSame }) {
            return exactCode
        }
        return stops.firstIndex { stop in
            let labelNorm = stop.label.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            return labelNorm == normalized || labelNorm.contains(normalized) || normalized.contains(labelNorm)
        }
    }

    static func build(
        gps: TrainGPSResponse?,
        details: TrainDetailsResponse?,
        connection: ConnectionStatusResponse?,
        portalKind: SNCFPortalKind = .tgv,
        now: Date = Date()
    ) -> TrainSnapshot {
        let stops = (details?.stops ?? []).filter { !$0.isRemoved }
        let resolvedKind: SNCFPortalKind = {
            if let c = details?.carrier?.uppercased(), c.contains("OUIGO") {
                return .ouigo
            }
            return portalKind
        }()
        let carrier = details?.carrier?.isEmpty == false ? details!.carrier! : resolvedKind.rawValue
        let trainLabel: String
        if let num = details?.number, !num.isEmpty {
            trainLabel = "\(carrier) \(num)"
        } else {
            trainLabel = carrier
        }

        let nextIdx = stops.firstIndex { stop in
            guard let date = stop.effectiveDate else { return false }
            return date > now
        }

        // Prefer exact distance totals from stop progress when available (Intercités & modern TGV portals)
        let totalTraveled = stops.compactMap { $0.progress?.traveledDistance }.reduce(0, +)
        let totalRemaining = stops.compactMap { $0.progress?.remainingDistance }.reduce(0, +)
        let totalDistance = totalTraveled + totalRemaining

        let progressFraction: Double
        if totalDistance > 0 {
            progressFraction = min(max(totalTraveled / totalDistance, 0), 1)
        } else if let apiPct = nextIdx.flatMap({ stops[$0].progress?.progressPercentage }) {
            let segmentCount = max(1, stops.count - 1)
            let completedSegments = Double(max(0, (nextIdx ?? 1) - 1))
            progressFraction = min(max((completedSegments + apiPct / 100.0) / Double(segmentCount), 0), 1)
        } else if let start = stops.first?.effectiveDate,
                  let end = stops.last?.effectiveDate,
                  end > start {
            let elapsed = now.timeIntervalSince(start)
            let total = end.timeIntervalSince(start)
            progressFraction = min(max(elapsed / total, 0), 1)
        } else {
            progressFraction = 0
        }

        let remainingDistanceKm: Int? = totalRemaining > 0
            ? Int((totalRemaining / 1000.0).rounded())
            : nil

        let delay = nextIdx.map { stops[$0].delayMinutes }
            ?? stops.last?.delayMinutes
            ?? 0

        return TrainSnapshot(
            portalKind: resolvedKind,
            trainLabel: trainLabel,
            speedKmh: gps?.speedKmh ?? 0,
            altitudeMeters: gps?.altitudeValue.map { Int($0.rounded()) },
            stops: stops,
            nextStopIndex: nextIdx,
            progressFraction: progressFraction,
            remainingDistanceKm: remainingDistanceKm,
            delayMinutes: delay,
            wifiActive: connection?.isOnline,
            connectionClass: connection?.travelClass,
            isLiveTelemetry: true,
            updatedAt: now
        )
    }

    /// Builds a snapshot when off train Wi-Fi using Apple Calendar schedule + live SNCF GTFS-RT delay.
    static func fromCalendar(
        _ train: ActiveCalendarTrain,
        realtimeDelayMinutes: Int = 0,
        now: Date = Date()
    ) -> TrainSnapshot {
        let delaySeconds = TimeInterval(max(0, realtimeDelayMinutes) * 60)
        let realArrival = train.arrivalDate.addingTimeInterval(delaySeconds)

        let originStop = TrainStop(
            code: "CAL_ORIGIN",
            label: train.originLabel,
            theoricDate: train.departureDate,
            realDate: train.departureDate
        )
        let destStop = TrainStop(
            code: "CAL_DEST",
            label: train.destinationLabel,
            theoricDate: train.arrivalDate,
            realDate: realArrival,
            isDelayed: realtimeDelayMinutes > 0,
            delayMinutes: realtimeDelayMinutes
        )

        let total = max(1, realArrival.timeIntervalSince(train.departureDate))
        let elapsed = now.timeIntervalSince(train.departureDate)
        let fraction = min(max(elapsed / total, 0), 1)
        let nextIdx: Int? = (now < train.departureDate) ? 0 : (now < realArrival ? 1 : nil)

        // Indicative visual speed for 3D rail motion when en route (not shown as live GPS km/h)
        let isEnRoute = (now >= train.departureDate && now < realArrival)
        let visualCruiseSpeed = isEnRoute ? (train.portalKind == .intercites ? 140 : 260) : 0

        return TrainSnapshot(
            portalKind: train.portalKind,
            trainLabel: train.trainLabel,
            speedKmh: visualCruiseSpeed,
            altitudeMeters: nil,
            stops: [originStop, destStop],
            nextStopIndex: nextIdx,
            progressFraction: fraction,
            remainingDistanceKm: nil,
            delayMinutes: realtimeDelayMinutes,
            wifiActive: false,
            connectionClass: train.seatInfo?.travelClass,
            isLiveTelemetry: false,
            updatedAt: now
        )
    }

    /// Merges a fresher GTFS-RT delay (e.g. from transport.data.gouv.fr) into upcoming stops when ahead of the onboard router.
    func applyingRealtimeDelay(_ realtimeDelayMinutes: Int) -> TrainSnapshot {
        guard realtimeDelayMinutes > 0 else { return self }
        let startIdx = nextStopIndex ?? stops.count
        var changed = false

        let updatedStops: [TrainStop] = stops.enumerated().map { idx, stop in
            guard idx >= startIdx, stop.delayMinutes < realtimeDelayMinutes else {
                return stop
            }
            changed = true
            let baseDate = stop.theoricDate ?? stop.realDate
            let adjustedReal = baseDate?.addingTimeInterval(TimeInterval(realtimeDelayMinutes * 60))
            return TrainStop(
                code: stop.code,
                label: stop.label,
                theoricDate: stop.theoricDate,
                realDate: adjustedReal,
                isDelayed: true,
                delayMinutes: realtimeDelayMinutes,
                isRemoved: stop.isRemoved,
                progress: stop.progress
            )
        }

        let mergedDelay = max(delayMinutes, realtimeDelayMinutes)
        guard changed || mergedDelay != delayMinutes else { return self }

        return TrainSnapshot(
            portalKind: portalKind,
            trainLabel: trainLabel,
            speedKmh: speedKmh,
            altitudeMeters: altitudeMeters,
            stops: updatedStops,
            nextStopIndex: nextStopIndex,
            progressFraction: progressFraction,
            remainingDistanceKm: remainingDistanceKm,
            delayMinutes: mergedDelay,
            wifiActive: wifiActive,
            connectionClass: connectionClass,
            isLiveTelemetry: isLiveTelemetry,
            updatedAt: updatedAt
        )
    }
}
