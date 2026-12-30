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
    let latitude: Double?
    let longitude: Double?
    let progress: StopProgress?
    let dwellMinutes: Int?

    private enum CodingKeys: String, CodingKey {
        case code
        case label
        case name
        case theoricDate
        case realDate
        case isDelayed
        case delay
        case isRemoved
        case coordinates
        case progress
        case arrival
        case departure
        case duration
        case stopDuration
        case dwellTime
    }

    private struct Coordinates: Decodable {
        let latitude: FlexibleDouble?
        let longitude: FlexibleDouble?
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
        latitude: Double? = nil,
        longitude: Double? = nil,
        progress: StopProgress? = nil,
        dwellMinutes: Int? = nil
    ) {
        self.id = "\(code)-\(label)"
        self.code = code
        self.label = label
        self.theoricDate = theoricDate
        self.realDate = realDate
        self.isDelayed = isDelayed
        self.delayMinutes = delayMinutes
        self.isRemoved = isRemoved
        self.latitude = latitude
        self.longitude = longitude
        self.progress = progress
        self.dwellMinutes = dwellMinutes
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
        let coords = try c.decodeIfPresent(Coordinates.self, forKey: .coordinates)
        self.latitude = coords?.latitude?.value
        self.longitude = coords?.longitude?.value
        self.progress = try c.decodeIfPresent(StopProgress.self, forKey: .progress)

        let arrDate = Self.parseISO8601(arrival?.realtimeDate ?? arrival?.realDate ?? arrival?.date)
        let depDate = Self.parseISO8601(departure?.realtimeDate ?? departure?.realDate ?? departure?.date)
        if let arrDate, let depDate, depDate > arrDate {
            let mins = Int((depDate.timeIntervalSince(arrDate) / 60.0).rounded())
            self.dwellMinutes = (1...180).contains(mins) ? mins : nil
        } else if let rawDuration = (try c.decodeIfPresent(FlexibleDouble.self, forKey: .duration)
            ?? c.decodeIfPresent(FlexibleDouble.self, forKey: .stopDuration)
            ?? c.decodeIfPresent(FlexibleDouble.self, forKey: .dwellTime))?.value,
            rawDuration.isFinite, rawDuration > 0 {
            let mins = rawDuration >= 60 ? Int((rawDuration / 60.0).rounded()) : Int(rawDuration.rounded())
            self.dwellMinutes = (1...180).contains(mins) ? mins : nil
        } else {
            self.dwellMinutes = nil
        }
    }

    var effectiveDate: Date? { realDate ?? theoricDate }

    private static let isoWithFractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let isoStandard = Date.ISO8601FormatStyle(includingFractionalSeconds: false)

    static func parseISO8601(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        if let date = try? isoWithFractional.parse(string) { return date }
        return try? isoStandard.parse(string)
    }
}

struct StopProgress: Codable, Sendable, Equatable {
    let progressPercentage: Double?
    let traveledDistance: Double? // meters
    let remainingDistance: Double? // meters
}

struct ConnectionStatisticsResponse: Codable, Sendable, Equatable {
    let quality: Int?
    let devices: Int?
}

// MARK: - Route Graph, Wi-Fi Coverage, Connections & Trip Stats

struct RouteCoordinate: Sendable, Equatable {
    let latitude: Double
    let longitude: Double
}

enum TrainGraphParser {
    /// Parses GeoJSON LineString / Feature / FeatureCollection from `/router/api/train/graph`.
    static func parse(from data: Data) -> [RouteCoordinate] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var coords: [RouteCoordinate] = []
        extractCoordinates(from: root, into: &coords)
        // Downsample to <= 180 points for smooth 60fps canvas rendering
        guard coords.count > 180 else { return coords }
        let strideStep = max(1, coords.count / 160)
        var sampled: [RouteCoordinate] = []
        for idx in stride(from: 0, to: coords.count, by: strideStep) {
            sampled.append(coords[idx])
        }
        if let last = coords.last, sampled.last != last {
            sampled.append(last)
        }
        return sampled
    }

    private static func extractCoordinates(from obj: Any, into result: inout [RouteCoordinate]) {
        if let dict = obj as? [String: Any] {
            if let rawCoords = dict["coordinates"] {
                extractCoordinates(from: rawCoords, into: &result)
            }
            if let geom = dict["geometry"] {
                extractCoordinates(from: geom, into: &result)
            }
            if let features = dict["features"] as? [Any] {
                for f in features { extractCoordinates(from: f, into: &result) }
            }
            if let points = dict["points"] as? [Any] {
                for p in points { extractCoordinates(from: p, into: &result) }
            }
            if let lat = (dict["latitude"] as? NSNumber)?.doubleValue ?? (dict["lat"] as? NSNumber)?.doubleValue,
               let lon = (dict["longitude"] as? NSNumber)?.doubleValue ?? (dict["lon"] as? NSNumber)?.doubleValue {
                result.append(RouteCoordinate(latitude: lat, longitude: lon))
            }
        } else if let arr = obj as? [Any] {
            if arr.count >= 2,
               let a = (arr[0] as? NSNumber)?.doubleValue,
               let b = (arr[1] as? NSNumber)?.doubleValue,
               !(arr[0] is [Any]) {
                // GeoJSON uses [longitude, latitude]
                result.append(RouteCoordinate(latitude: b, longitude: a))
            } else {
                for item in arr { extractCoordinates(from: item, into: &result) }
            }
        }
    }
}

struct CoverageSummary: Sendable, Equatable {
    /// Upcoming signal levels normalized 0...5 (left = now, right = ahead).
    let upcomingLevels: [Int]
    /// Estimated minutes until next weak/dead zone (quality <= 1), nil if signal looks clear.
    let nextWeakZoneMinutes: Int?

    static func parse(from data: Data, fallbackQuality: Int? = nil) -> CoverageSummary? {
        var levels: [Int] = []
        if let obj = try? JSONSerialization.jsonObject(with: data) {
            extractLevels(from: obj, into: &levels)
        }
        if levels.isEmpty {
            guard let q = fallbackQuality else { return nil }
            return CoverageSummary(upcomingLevels: [min(max(q, 0), 5)], nextWeakZoneMinutes: q <= 1 ? 0 : nil)
        }

        // Sample up to 16 upcoming bars
        let slice = Array(levels.prefix(32))
        let step = max(1, slice.count / 16)
        var bars: [Int] = []
        for idx in stride(from: 0, to: slice.count, by: step) {
            bars.append(min(max(slice[idx], 0), 5))
            if bars.count == 16 { break }
        }

        // Each coverage point typically represents ~1-2 min ahead along the line
        let weakIdx = bars.firstIndex(where: { $0 <= 1 })
        let weakMin = weakIdx.map { $0 * 2 }

        return CoverageSummary(upcomingLevels: bars, nextWeakZoneMinutes: weakMin)
    }

    private static func extractLevels(from obj: Any, into levels: inout [Int]) {
        if let arr = obj as? [Any] {
            for item in arr { extractLevels(from: item, into: &levels) }
        } else if let dict = obj as? [String: Any] {
            for key in ["quality", "level", "coverage", "signal", "value", "score", "networkQuality"] {
                if let num = dict[key] as? NSNumber {
                    let raw = num.intValue
                    levels.append(raw > 5 ? min(5, max(0, raw / 20)) : raw)
                    return
                }
                if let str = dict[key] as? String {
                    let lower = str.lowercased()
                    if let n = Int(lower) {
                        levels.append(n > 5 ? min(5, max(0, n / 20)) : n)
                        return
                    } else if lower.contains("high") || lower.contains("good") || lower.contains("4g") || lower.contains("5g") {
                        levels.append(5); return
                    } else if lower.contains("med") || lower.contains("mod") || lower.contains("3g") {
                        levels.append(3); return
                    } else if lower.contains("low") || lower.contains("poor") || lower.contains("weak") || lower.contains("2g") {
                        levels.append(1); return
                    } else if lower.contains("none") || lower.contains("no_") || lower.contains("dead") || lower.contains("null") {
                        levels.append(0); return
                    }
                }
            }
            for key in ["features", "properties", "data", "points", "coverage", "items", "segments"] {
                if let sub = dict[key] { extractLevels(from: sub, into: &levels) }
            }
        }
    }
}

struct StationDeparture: Sendable, Equatable, Identifiable {
    let id: String
    let trainLabel: String
    let destination: String
    let scheduledTime: String
    let delayMinutes: Int
    let platform: String?

    static func parse(from data: Data) -> [StationDeparture] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let items: [[String: Any]]
        if let arr = root as? [[String: Any]] {
            items = arr
        } else if let dict = root as? [String: Any] {
            items = (dict["departures"] as? [[String: Any]])
                ?? (dict["trains"] as? [[String: Any]])
                ?? (dict["data"] as? [[String: Any]])
                ?? []
        } else {
            return []
        }

        var result: [StationDeparture] = []
        for (idx, item) in items.prefix(6).enumerated() {
            let dest = str(item, ["destination", "direction", "terminus", "arrivalStation"])
                ?? (item["destination"] as? [String: Any]).flatMap { str($0, ["label", "name"]) }
                ?? ""
            guard !dest.isEmpty else { continue }

            let carrier = str(item, ["carrier", "type", "transportMode", "mode"]) ?? "Train"
            let num = str(item, ["number", "trainNumber", "num"]) ?? ""
            let label = num.isEmpty ? carrier : "\(carrier) \(num)"

            let rawTime = str(item, ["realDate", "realtimeDate", "departureTime", "date", "time", "theoricDate"]) ?? ""
            let formattedTime = formatClock(rawTime)

            let delay = (item["delay"] as? NSNumber)?.intValue
                ?? (item["delayMinutes"] as? NSNumber)?.intValue
                ?? 0
            let platform = str(item, ["platform", "track", "voie", "quai"])

            result.append(StationDeparture(
                id: "\(idx)-\(label)-\(formattedTime)",
                trainLabel: label,
                destination: dest,
                scheduledTime: formattedTime,
                delayMinutes: max(0, delay),
                platform: platform
            ))
        }
        return result
    }

    private static func str(_ dict: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let s = dict[key] as? String, !s.trimmingCharacters(in: .whitespaces).isEmpty {
                return s.trimmingCharacters(in: .whitespaces)
            }
            if let n = dict[key] as? NSNumber {
                return n.stringValue
            }
        }
        return nil
    }

    private static func formatClock(_ raw: String) -> String {
        if raw.count == 5, raw.contains(":") { return raw }
        if let d = TrainStop.parseISO8601(raw) {
            return Formatters.clock(d)
        }
        return raw.isEmpty ? "—" : raw
    }
}

struct TripStats: Sendable, Equatable {
    var maxSpeedKmh: Int = 0
    var speedSum: Int = 0
    var sampleCount: Int = 0
    var altitudeMeters: Int?
    var wifiQuality: Int?
    var connectedDevices: Int?
    var traveledDistanceKm: Int?

    var averageSpeedKmh: Int {
        guard sampleCount > 0 else { return 0 }
        return Int((Double(speedSum) / Double(sampleCount)).rounded())
    }

    mutating func record(snapshot: TrainSnapshot) {
        if snapshot.isLiveTelemetry && snapshot.speedKmh > 0 {
            maxSpeedKmh = max(maxSpeedKmh, snapshot.speedKmh)
            speedSum += snapshot.speedKmh
            sampleCount += 1
        }
        if let alt = snapshot.altitudeMeters {
            altitudeMeters = alt
        }
        if let q = snapshot.wifiQuality {
            wifiQuality = q
        }
        if let dev = snapshot.connectedDevices {
            connectedDevices = dev
        }
        let traveledMeters = snapshot.stops.compactMap { $0.progress?.traveledDistance }.reduce(0, +)
        if traveledMeters > 0 {
            traveledDistanceKm = Int((traveledMeters / 1000.0).rounded())
        }
    }
}

// MARK: - Onboard Services (Bar Attendance, Food Trolley, Destination Weather, Nearby POI)

private func firstInt(in dict: [String: Any], keys: [String], extractDigits: Bool = false) -> Int? {
    for key in keys {
        if let num = dict[key] as? NSNumber {
            return num.intValue
        }
        if extractDigits, let str = dict[key] as? String {
            let digits = str.filter(\.isNumber)
            if let value = Int(digits) {
                return value
            }
        }
    }
    return nil
}

private func firstDouble(in dict: [String: Any], keys: [String]) -> Double? {
    for key in keys {
        if let num = dict[key] as? NSNumber {
            return num.doubleValue
        }
    }
    return nil
}

private func firstString(in dict: [String: Any], keys: [String]) -> String? {
    for key in keys {
        if let str = dict[key] as? String {
            return str
        }
    }
    return nil
}

enum BarCrowdLevel: Int, Sendable, Equatable {
    case low = 1
    case moderate = 2
    case high = 3
    case closed = 0
}

struct BarAttendanceInfo: Sendable, Equatable {
    let level: BarCrowdLevel
    let waitingMinutes: Int?
    let coachNumber: Int?

    static func parse(from data: Data) -> BarAttendanceInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let dict = (root["data"] as? [String: Any]) ?? root

        if let isOpen = (dict["open"] as? Bool) ?? (dict["isOpen"] as? Bool), !isOpen {
            return BarAttendanceInfo(level: .closed, waitingMinutes: nil, coachNumber: nil)
        }

        let wait = firstInt(in: dict, keys: ["waitingTime", "waitMinutes", "queueTime"])
        let coach = firstInt(in: dict, keys: ["coach", "coachNumber"], extractDigits: true)

        let level: BarCrowdLevel
        if let rawLevel = firstInt(in: dict, keys: ["attendance", "level", "crowdLevel"]) {
            switch rawLevel {
            case ...0: level = .closed
            case 1: level = .low
            case 2: level = .moderate
            default: level = .high
            }
        } else if let str = firstString(in: dict, keys: ["attendance", "status", "level"])?.lowercased() {
            if str.contains("clos") || str.contains("ferm") { level = .closed }
            else if str.contains("high") || str.contains("fort") || str.contains("busy") { level = .high }
            else if str.contains("med") || str.contains("mod") { level = .moderate }
            else { level = .low }
        } else if let wait {
            level = wait <= 3 ? .low : (wait <= 8 ? .moderate : .high)
        } else {
            return nil
        }

        return BarAttendanceInfo(level: level, waitingMinutes: wait, coachNumber: coach)
    }
}

struct FoodTrolleyInfo: Sendable, Equatable {
    let coachNumber: Int
    let nextCoachNumber: Int?
    let direction: String?

    init(coachNumber: Int, nextCoachNumber: Int? = nil, direction: String? = nil) {
        self.coachNumber = coachNumber
        self.nextCoachNumber = nextCoachNumber
        self.direction = direction
    }

    static func parse(from data: Data) -> FoodTrolleyInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let dict = (root["data"] as? [String: Any]) ?? root

        let coach = firstInt(in: dict, keys: ["current", "coach", "coachNumber", "car", "position"], extractDigits: true)
        guard let coach, coach > 0 else { return nil }
        let nextCoach = firstInt(in: dict, keys: ["next", "nextCoach"], extractDigits: true)
        let dir = dict["direction"] as? String
        return FoodTrolleyInfo(coachNumber: coach, nextCoachNumber: nextCoach, direction: dir)
    }
}

struct DestinationWeather: Sendable, Equatable {
    let temperatureC: Int
    let symbolName: String

    static func parse(from data: Data) -> DestinationWeather? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let dict = (root["current"] as? [String: Any])
            ?? (root["data"] as? [String: Any])
            ?? root

        let nestedTemp: Double? = (dict["temperature"] as? [String: Any]).flatMap {
            firstDouble(in: $0, keys: ["current", "value", "temp"])
        }
        let tempNum = nestedTemp ?? firstDouble(in: dict, keys: ["temperature", "temp", "tempC"])
        guard let tempNum, tempNum > -60 && tempNum < 60 else { return nil }

        let iconCode = (firstString(in: dict, keys: ["weatherIcon", "icon"]) ?? "").lowercased()
        let isNight = iconCode.hasSuffix("n")
        let weatherId = firstInt(in: dict, keys: ["weatherId", "id"])

        let symbol: String
        if let wid = weatherId {
            switch wid {
            case 200..<300: symbol = "cloud.bolt.rain.fill"
            case 300..<600: symbol = "cloud.rain.fill"
            case 600..<700: symbol = "cloud.snow.fill"
            case 700..<800: symbol = "cloud.fog.fill"
            case 800: symbol = isNight ? "moon.stars.fill" : "sun.max.fill"
            case 801...802: symbol = isNight ? "cloud.moon.fill" : "cloud.sun.fill"
            default: symbol = "cloud.fill"
            }
        } else {
            let cond = (firstString(in: dict, keys: ["condition", "weather", "icon", "description"]) ?? "").lowercased()
            if cond.contains("storm") || cond.contains("orag") || cond.contains("thunder") {
                symbol = "cloud.bolt.rain.fill"
            } else if cond.contains("snow") || cond.contains("neig") {
                symbol = "cloud.snow.fill"
            } else if cond.contains("rain") || cond.contains("plui") || cond.contains("shower") {
                symbol = "cloud.rain.fill"
            } else if cond.contains("fog") || cond.contains("brouil") || cond.contains("mist") {
                symbol = "cloud.fog.fill"
            } else if cond.contains("partly") || cond.contains("éclairc") {
                symbol = "cloud.sun.fill"
            } else if cond.contains("cloud") || cond.contains("nuag") || cond.contains("overcast") {
                symbol = "cloud.fill"
            } else {
                symbol = "sun.max.fill"
            }
        }

        return DestinationWeather(temperatureC: Int(tempNum.rounded()), symbolName: symbol)
    }
}

enum WindowSide: String, Sendable, Equatable {
    case left
    case right
}

enum GeoBearing {
    /// Initial forward bearing in degrees [0, 360) from (lat1, lon1) to (lat2, lon2).
    static func degrees(fromLat lat1: Double, lon1: Double, toLat lat2: Double, lon2: Double) -> Double? {
        guard hypot(lat2 - lat1, lon2 - lon1) >= 1e-6 else { return nil }
        let phi1 = lat1 * .pi / 180
        let phi2 = lat2 * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let y = sin(dLon) * cos(phi2)
        let x = cos(phi1) * sin(phi2) - sin(phi1) * cos(phi2) * cos(dLon)
        let deg = atan2(y, x) * 180 / .pi
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Projects a GPS fix onto consecutive stop segments and returns the closest leg `(legIndex, fraction, distanceKm)`.
    static func projectOntoStops(
        lat: Double,
        lon: Double,
        stops: [TrainStop]
    ) -> (legIndex: Int, t: Double, distanceKm: Double)? {
        guard stops.count >= 2,
              lat.isFinite, lon.isFinite,
              (-90...90).contains(lat), (-180...180).contains(lon),
              !(abs(lat) < 1e-6 && abs(lon) < 1e-6) else {
            return nil
        }

        let cosLat = cos(lat * .pi / 180)
        let kmPerDegLat = 111.32
        let kmPerDegLon = 111.32 * max(0.1, cosLat)

        var best: (legIndex: Int, t: Double, distanceKm: Double)?

        for i in 0..<(stops.count - 1) {
            guard let aLat = stops[i].latitude, let aLon = stops[i].longitude,
                  let bLat = stops[i + 1].latitude, let bLon = stops[i + 1].longitude else {
                continue
            }
            let ax = (aLon - lon) * kmPerDegLon
            let ay = (aLat - lat) * kmPerDegLat
            let bx = (bLon - lon) * kmPerDegLon
            let by = (bLat - lat) * kmPerDegLat

            let dx = bx - ax
            let dy = by - ay
            let lenSq = dx * dx + dy * dy
            let t: Double
            if lenSq > 1e-9 {
                // Project origin (0, 0) onto segment A->B
                t = min(max((-(ax * dx + ay * dy)) / lenSq, 0), 1)
            } else {
                t = 0
            }
            let px = ax + t * dx
            let py = ay + t * dy
            let distKm = hypot(px, py)

            if best == nil || distKm < best!.distanceKm {
                best = (i, t, distKm)
            }
        }

        guard let best, best.distanceKm <= 25.0 else { return nil }
        return best
    }

    /// Great-circle distance in kilometers between two coordinates.
    static func distanceKm(fromLat lat1: Double, lon1: Double, toLat lat2: Double, lon2: Double) -> Double {
        let r = 6371.0
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return r * 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
    }
}

struct NearbyPOI: Sendable, Equatable {
    let name: String
    let category: String?
    let latitude: Double?
    let longitude: Double?

    init(name: String, category: String? = nil, latitude: Double? = nil, longitude: Double? = nil) {
        self.name = name
        self.category = category
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Determines whether this POI is visible on the left or right window relative to the train's travel heading.
    func windowSide(fromLatitude trainLat: Double?, longitude trainLon: Double?, heading: Double?) -> WindowSide? {
        guard let trainLat, let trainLon, let heading,
              let poiLat = latitude, let poiLon = longitude,
              heading.isFinite,
              let bearing = GeoBearing.degrees(fromLat: trainLat, lon1: trainLon, toLat: poiLat, lon2: poiLon) else {
            return nil
        }
        var rel = (bearing - heading).truncatingRemainder(dividingBy: 360)
        if rel > 180 { rel -= 360 }
        if rel <= -180 { rel += 360 }
        if rel > 15 && rel < 165 { return .right }
        if rel < -15 && rel > -165 { return .left }
        return nil
    }

    static func parse(from data: Data) -> NearbyPOI? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let first: [String: Any]?
        if let arr = root as? [[String: Any]] {
            first = arr.first
        } else if let dict = root as? [String: Any] {
            var found: [String: Any]?
            for key in ["pois", "items", "data"] {
                if let list = dict[key] as? [[String: Any]], let head = list.first {
                    found = head
                    break
                }
            }
            first = found ?? dict
        } else {
            first = nil
        }

        guard let item = first,
              let rawName = firstString(in: item, keys: ["name", "title", "label"]) else {
            return nil
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }

        let cat = firstString(in: item, keys: ["category", "type"])?.trimmingCharacters(in: .whitespacesAndNewlines)
        let (lat, lon) = extractCoords(from: item)
        return NearbyPOI(name: name, category: cat, latitude: lat, longitude: lon)
    }

    private static func extractCoords(from item: [String: Any]) -> (Double?, Double?) {
        let candidate: (Double, Double)? = {
            if let lat = parseCoord(item, keys: ["latitude", "lat"]),
               let lon = parseCoord(item, keys: ["longitude", "lon", "lng"]) {
                return (lat, lon)
            }
            for containerKey in ["coordinates", "location", "position", "geo"] {
                if let sub = item[containerKey] as? [String: Any],
                   let lat = parseCoord(sub, keys: ["latitude", "lat"]),
                   let lon = parseCoord(sub, keys: ["longitude", "lon", "lng"]) {
                    return (lat, lon)
                }
                if let arr = item[containerKey] as? [Any], arr.count >= 2,
                   let lon = (arr[0] as? NSNumber)?.doubleValue,
                   let lat = (arr[1] as? NSNumber)?.doubleValue {
                    return (lat, lon)
                }
            }
            if let geom = item["geometry"] as? [String: Any],
               let arr = geom["coordinates"] as? [Any], arr.count >= 2,
               let lon = (arr[0] as? NSNumber)?.doubleValue,
               let lat = (arr[1] as? NSNumber)?.doubleValue {
                return (lat, lon)
            }
            return nil
        }()

        guard let (lat, lon) = candidate,
              lat.isFinite, lon.isFinite,
              (-90...90).contains(lat), (-180...180).contains(lon),
              !(abs(lat) < 1e-6 && abs(lon) < 1e-6) else {
            return (nil, nil)
        }
        return (lat, lon)
    }

    private static func parseCoord(_ dict: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let num = dict[key] as? NSNumber { return num.doubleValue }
            if let str = dict[key] as? String, let val = Double(str) { return val }
        }
        return nil
    }
}

// MARK: - SNCF Garantie 30 min (G30)

enum G30Claim {
    static let thresholdMinutes = 30
    static let claimURLFR = URL(string: "https://www.sncf-voyageurs.com/fr/contactez-nous/demande-et-reclamation/?path=%2FTR")!
    static let claimURLEN = URL(string: "https://www.sncf-voyageurs.com/en/contact-us/request-and-claim/?path=%2FTR")!
    static var claimURL: URL { L10n.isFrench ? claimURLFR : claimURLEN }

    static func isEligible(delayMinutes: Int) -> Bool {
        delayMinutes >= thresholdMinutes
    }

    /// Official SNCF G30 refund tiers: 25% (30–119 min), 50% (120–179 min), 75% (180+ min).
    static func compensationPercent(for delayMinutes: Int) -> Int? {
        switch delayMinutes {
        case 180...: return 75
        case 120..<180: return 50
        case 30..<120: return 25
        default: return nil
        }
    }

    private static let summaryDateStyle = Date.VerbatimFormatStyle(
        format: "\(day: .twoDigits)/\(month: .twoDigits)/\(year: .defaultDigits)",
        timeZone: .current,
        calendar: .current
    )

    static func summaryText(
        trainLabel: String,
        origin: String,
        destination: String,
        date: Date,
        delayMinutes: Int,
        bookingReference: String?
    ) -> String {
        var lines = [
            "\(L10n.tr("Train", "Train")) : \(trainLabel)",
            "\(L10n.tr("Trajet", "Trip")) : \(origin) → \(destination)",
            "\(L10n.tr("Date", "Date")) : \(date.formatted(summaryDateStyle))",
            "\(L10n.tr("Retard constaté", "Observed delay")) : +\(delayMinutes) min"
        ]
        if let ref = bookingReference, !ref.isEmpty {
            lines.append("\(L10n.tr("Dossier", "Booking ref")) : \(ref)")
        }
        return lines.joined(separator: "\n")
    }
}

struct BarMenuItem: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let priceEur: Double?
    let available: Bool
    let category: String?

    var formattedPrice: String? {
        guard let priceEur, priceEur > 0 else { return nil }
        return String(format: "%.2f €", priceEur).replacingOccurrences(of: ".", with: ",")
    }

    static func parse(from data: Data) -> [BarMenuItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var rawItems: [[String: Any]] = []

        if let arr = root as? [[String: Any]] {
            rawItems = arr
        } else if let dict = root as? [String: Any] {
            // 1. Nested category groups: products: [{ filter: "...", products: [...] }] or categories: [{ products: [...] }]
            for groupKey in ["products", "categories"] {
                if let groups = dict[groupKey] as? [[String: Any]] {
                    for group in groups {
                        if let nested = (group["products"] as? [[String: Any]]) ?? (group["items"] as? [[String: Any]]) {
                            let catName = firstString(in: group, keys: ["filter", "name", "label", "title"])
                            for var item in nested {
                                if item["category"] == nil, let catName {
                                    item["category"] = catName
                                }
                                rawItems.append(item)
                            }
                        } else if firstString(in: group, keys: ["name", "label", "title"]) != nil {
                            rawItems.append(group)
                        }
                    }
                }
            }
            // 2. Flat product/menu lists fallback
            for key in ["items", "menu", "filteredProducts", "filteredMenus", "menus", "data"] {
                if let arr = dict[key] as? [[String: Any]], !arr.isEmpty {
                    rawItems.append(contentsOf: arr)
                }
            }
        }

        var seenNames = Set<String>()
        var results: [BarMenuItem] = []
        for (idx, item) in rawItems.enumerated() {
            guard let rawName = firstString(in: item, keys: ["name", "label", "title"]) else { continue }
            let name = rawName
                .replacingOccurrences(of: "\u{00A0}", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            let dedupKey = name.lowercased()
            guard !seenNames.contains(dedupKey) else { continue }
            seenNames.insert(dedupKey)

            var price = firstDouble(in: item, keys: ["price", "priceEur", "amount"])
            if price == nil, let priceStr = firstString(in: item, keys: ["price", "priceEur", "amount"]) {
                let normalized = priceStr
                    .replacingOccurrences(of: ",", with: ".")
                    .filter { $0.isNumber || $0 == "." }
                if let parsed = Double(normalized), parsed > 0 {
                    price = parsed
                }
            }
            if let p = price, p > 100 {
                // Convert cents (e.g. 390 -> 3.90 €)
                price = p / 100.0
            }

            let available: Bool
            if let flag = item["available"] as? Bool {
                available = flag
            } else if let flag = item["inStock"] as? Bool {
                available = flag
            } else if let soldOut = item["soldOut"] as? Bool {
                available = !soldOut
            } else if let dispo = item["Disponibilité à la carte"] as? String {
                available = dispo.uppercased() != "NON"
            } else if let stock = firstInt(in: item, keys: ["stock", "quantity"]) {
                available = stock > 0
            } else {
                available = true
            }

            let category = firstString(in: item, keys: ["filter", "category", "type"])
            let id = firstString(in: item, keys: ["id", "sku", "code"])
                ?? (item["id"] as? NSNumber).map { "\($0.intValue)-\(idx)" }
                ?? "\(idx)-\(name)"
            results.append(BarMenuItem(id: id, name: name, priceEur: price, available: available, category: category))
        }
        return Array(results.prefix(40))
    }
}

struct OnboardServicesInfo: Sendable, Equatable {
    var bar: BarAttendanceInfo?
    var barMenu: [BarMenuItem] = []
    var trolley: FoodTrolleyInfo?
    var weather: DestinationWeather?
    var nearbyPOI: NearbyPOI?

    var hasAnyServiceCard: Bool {
        bar != nil || !barMenu.isEmpty || trolley != nil || nearbyPOI != nil
    }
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
    let latitude: Double?
    let longitude: Double?
    let heading: Double?
    let stops: [TrainStop]
    let nextStopIndex: Int?
    let progressFraction: Double // 0.0 ... 1.0
    let remainingDistanceKm: Int?
    let delayMinutes: Int
    let wifiActive: Bool?
    let wifiQuality: Int?
    let connectedDevices: Int?
    let connectionClass: String?
    let isLiveTelemetry: Bool
    let updatedAt: Date

    var origin: TrainStop? { stops.first }
    var destination: TrainStop? { stops.last }
    var nextStop: TrainStop? {
        guard let idx = nextStopIndex, stops.indices.contains(idx) else { return nil }
        return stops[idx]
    }

    /// Continuous stop-index position along the timeline (e.g. 4.35 = 35% between stop 4 and stop 5).
    var liveTimelinePosition: Double? {
        guard stops.count >= 2,
              let lat = latitude, let lon = longitude,
              let proj = GeoBearing.projectOntoStops(lat: lat, lon: lon, stops: stops) else {
            return nil
        }
        return Double(proj.legIndex) + proj.t
    }

    /// Best-available travel heading in degrees [0, 360): live GPS heading, or bearing toward the next stop.
    var effectiveHeading: Double? {
        if let heading, heading.isFinite, heading >= 0, heading <= 360 {
            return heading
        }
        if let lat = latitude, let lon = longitude,
           let nextLat = nextStop?.latitude, let nextLon = nextStop?.longitude {
            return GeoBearing.degrees(fromLat: lat, lon1: lon, toLat: nextLat, lon2: nextLon)
        }
        return nil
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

    /// Computes GPS-based progress fraction and remaining distance (km) along `startIdx...destIdx`
    /// when the onboard router's odometer lags behind or hallucinates 100% completion.
    private func gpsProgressMetrics(from startIdx: Int, to destIdx: Int) -> (fraction: Double, remainingKm: Int)? {
        guard startIdx < destIdx,
              let pos = liveTimelinePosition,
              pos < Double(destIdx) - 0.005 else {
            return nil
        }

        var totalKm = 0.0
        var traveledKm = 0.0
        for i in startIdx..<destIdx {
            let legKm: Double
            let routerTotal = (stops[i].progress?.traveledDistance ?? 0) + (stops[i].progress?.remainingDistance ?? 0)
            if routerTotal > 100 {
                legKm = routerTotal / 1000.0
            } else if let aLat = stops[i].latitude, let aLon = stops[i].longitude,
                      let bLat = stops[i + 1].latitude, let bLon = stops[i + 1].longitude {
                // Apply ~1.12 rail curvature factor over straight-line distance
                legKm = GeoBearing.distanceKm(fromLat: aLat, lon1: aLon, toLat: bLat, lon2: bLon) * 1.12
            } else {
                legKm = 1.0
            }

            totalKm += legKm
            let legProgress = min(max(pos - Double(i), 0.0), 1.0)
            traveledKm += legKm * legProgress
        }

        guard totalKm > 0 else { return nil }
        let remainingKm = max(1, Int((totalKm - traveledKm).rounded()))
        let fraction = min(max(traveledKm / totalKm, 0.0), 0.99)
        return (fraction, remainingKm)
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
        let remainingKm: Int?
        if remaining <= 100, let gpsFallback = gpsProgressMetrics(from: startIdx, to: destIdx) {
            // Router claims leg is 100% finished, but live GPS proves the train hasn't reached destIdx yet
            fraction = gpsFallback.fraction
            remainingKm = gpsFallback.remainingKm
        } else if totalDist > 0 {
            fraction = min(max(traveled / totalDist, 0), 1)
            remainingKm = remaining > 0 ? Int((remaining / 1000.0).rounded()) : nil
        } else if let gpsFallback = gpsProgressMetrics(from: startIdx, to: destIdx) {
            fraction = gpsFallback.fraction
            remainingKm = gpsFallback.remainingKm
        } else if let start = originStop.effectiveDate,
                  let end = destStop.effectiveDate,
                  end > start {
            fraction = min(max(updatedAt.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
            remainingKm = nil
        } else {
            fraction = 0
            remainingKm = nil
        }

        let remainingTime = destStop.effectiveDate.map { max(0, $0.timeIntervalSince(updatedAt)) }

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
        statistics: ConnectionStatisticsResponse? = nil,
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

        // 1. Prefer live physical GPS projection onto the stop polyline (immune to stale/hallucinated
        //    onboard router clocks when a train is severely delayed or stopped on the tracks).
        // 2. Fallback to portal odometer remainingDistance per leg.
        // 3. Fallback to stop timestamps.
        let gpsProjection: (legIndex: Int, t: Double, distanceKm: Double)? = {
            guard let lat = gps?.latitude?.value, let lon = gps?.longitude?.value else { return nil }
            return GeoBearing.projectOntoStops(lat: lat, lon: lon, stops: stops)
        }()

        let hasOdometerProgress = stops.contains { $0.progress?.remainingDistance != nil }
        let nextIdx: Int?
        if let proj = gpsProjection {
            let liveSpeed = gps?.speedKmh ?? 0
            let atLegOriginStation: Bool = {
                guard proj.t < 0.03,
                      let lat = gps?.latitude?.value, let lon = gps?.longitude?.value,
                      let sLat = stops[proj.legIndex].latitude, let sLon = stops[proj.legIndex].longitude else {
                    return false
                }
                let distToStation = GeoBearing.distanceKm(fromLat: lat, lon1: lon, toLat: sLat, lon2: sLon)
                return distToStation <= 0.8 && liveSpeed <= 10
            }()

            if atLegOriginStation {
                nextIdx = proj.legIndex
            } else {
                nextIdx = min(proj.legIndex + 1, stops.count - 1)
            }
        } else if hasOdometerProgress,
           let activeLegIdx = stops.firstIndex(where: { ($0.progress?.remainingDistance ?? 0) > 100 }) {
            let leg = stops[activeLegIdx]
            let hasDepartedOrigin = (leg.progress?.traveledDistance ?? 0) > 0
                || (leg.effectiveDate.map { $0 <= now } ?? true)
            if activeLegIdx == 0 && !hasDepartedOrigin {
                nextIdx = 0
            } else {
                nextIdx = min(activeLegIdx + 1, stops.count - 1)
            }
        } else {
            nextIdx = stops.firstIndex { stop in
                guard let date = stop.effectiveDate else { return false }
                return date > now
            }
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
            latitude: gps?.latitude?.value,
            longitude: gps?.longitude?.value,
            heading: gps?.heading?.value,
            stops: stops,
            nextStopIndex: nextIdx,
            progressFraction: progressFraction,
            remainingDistanceKm: remainingDistanceKm,
            delayMinutes: delay,
            wifiActive: connection?.isOnline,
            wifiQuality: statistics?.quality,
            connectedDevices: statistics?.devices,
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
            latitude: nil,
            longitude: nil,
            heading: nil,
            stops: [originStop, destStop],
            nextStopIndex: nextIdx,
            progressFraction: fraction,
            remainingDistanceKm: nil,
            delayMinutes: realtimeDelayMinutes,
            wifiActive: false,
            wifiQuality: nil,
            connectedDevices: nil,
            connectionClass: train.seatInfo?.travelClass,
            isLiveTelemetry: false,
            updatedAt: now
        )
    }

    /// Merges a fresher GTFS-RT delay (e.g. from transport.data.gouv.fr) into upcoming stops when ahead of the onboard router.
    func applyingRealtimeDelay(_ realtimeDelayMinutes: Int) -> TrainSnapshot {
        guard realtimeDelayMinutes > 0 else { return self }
        let hasPhysicalPosition = (latitude != nil && longitude != nil)
            || stops.contains { $0.progress?.remainingDistance != nil }
        let delaySeconds = TimeInterval(realtimeDelayMinutes * 60)

        let startIdx: Int
        if hasPhysicalPosition, let nextStopIndex {
            startIdx = nextStopIndex
        } else {
            let shiftedNext = stops.firstIndex { stop in
                guard let base = stop.theoricDate ?? stop.realDate else { return false }
                return base.addingTimeInterval(delaySeconds) > updatedAt
            }
            startIdx = min(nextStopIndex ?? stops.count, shiftedNext ?? stops.count)
        }

        var changed = false

        let updatedStops: [TrainStop] = stops.enumerated().map { idx, stop in
            guard idx >= startIdx, stop.delayMinutes < realtimeDelayMinutes else {
                return stop
            }
            changed = true
            let baseDate = stop.theoricDate ?? stop.realDate
            let adjustedReal = baseDate?.addingTimeInterval(delaySeconds)
            return TrainStop(
                code: stop.code,
                label: stop.label,
                theoricDate: stop.theoricDate,
                realDate: adjustedReal,
                isDelayed: true,
                delayMinutes: realtimeDelayMinutes,
                isRemoved: stop.isRemoved,
                latitude: stop.latitude,
                longitude: stop.longitude,
                progress: stop.progress,
                dwellMinutes: stop.dwellMinutes
            )
        }

        let resolvedNextStopIndex: Int?
        if hasPhysicalPosition {
            resolvedNextStopIndex = nextStopIndex
        } else {
            resolvedNextStopIndex = updatedStops.firstIndex { stop in
                guard let date = stop.effectiveDate else { return false }
                return date > updatedAt
            }
        }

        let mergedDelay = max(delayMinutes, realtimeDelayMinutes)
        guard changed || mergedDelay != delayMinutes || resolvedNextStopIndex != nextStopIndex else { return self }

        return TrainSnapshot(
            portalKind: portalKind,
            trainLabel: trainLabel,
            speedKmh: speedKmh,
            altitudeMeters: altitudeMeters,
            latitude: latitude,
            longitude: longitude,
            heading: heading,
            stops: updatedStops,
            nextStopIndex: resolvedNextStopIndex,
            progressFraction: progressFraction,
            remainingDistanceKm: remainingDistanceKm,
            delayMinutes: mergedDelay,
            wifiActive: wifiActive,
            wifiQuality: wifiQuality,
            connectedDevices: connectedDevices,
            connectionClass: connectionClass,
            isLiveTelemetry: isLiveTelemetry,
            updatedAt: updatedAt
        )
    }

    /// Rebuilds a live GPS snapshot using cached route stops when the onboard SNCF router
    /// wipes `/train/details` after the scheduled arrival time during severe delays.
    func restoringCachedRoute(trainLabel cachedLabel: String, stops cachedStops: [TrainStop]) -> TrainSnapshot {
        guard stops.isEmpty, !cachedStops.isEmpty else { return self }
        let gps = TrainGPSResponse(
            success: true,
            fix: 3,
            timestamp: FlexibleDouble(updatedAt.timeIntervalSince1970),
            latitude: latitude.map(FlexibleDouble.init),
            longitude: longitude.map(FlexibleDouble.init),
            altitude: altitudeMeters.map { FlexibleDouble(Double($0)) },
            speed: FlexibleDouble(Double(speedKmh) / 3.6),
            heading: heading.map(FlexibleDouble.init)
        )
        let parts = cachedLabel.split(separator: " ")
        let num = parts.last.map(String.init).flatMap { $0.allSatisfy(\.isNumber) ? $0 : nil }
        let carrier = num != nil ? parts.dropLast().joined(separator: " ") : cachedLabel
        let details = TrainDetailsResponse(number: num, carrier: carrier.isEmpty ? nil : carrier, stops: cachedStops)
        let conn = ConnectionStatusResponse(
            active: wifiActive,
            grant: wifiActive,
            travelClass: connectionClass,
            statusCode: nil,
            statusDescription: nil,
            grantedBandwidth: nil,
            remainingData: nil,
            consumedData: nil
        )
        let stats = ConnectionStatisticsResponse(quality: wifiQuality, devices: connectedDevices)
        return TrainSnapshot.build(
            gps: gps,
            details: details,
            connection: conn,
            statistics: stats,
            portalKind: portalKind,
            now: updatedAt
        )
    }
}

// MARK: - Persistent Route Cache (survives router wipes & app restarts during severe delays)

struct CachedRoute: Codable, Sendable, Equatable {
    struct CachedStop: Codable, Sendable, Equatable {
        let code: String
        let label: String
        let theoricDate: Date?
        let realDate: Date?
        let isDelayed: Bool
        let delayMinutes: Int
        let latitude: Double?
        let longitude: Double?
        let dwellMinutes: Int?

        init(from stop: TrainStop) {
            self.code = stop.code
            self.label = stop.label
            self.theoricDate = stop.theoricDate
            self.realDate = stop.realDate
            self.isDelayed = stop.isDelayed
            self.delayMinutes = stop.delayMinutes
            self.latitude = stop.latitude
            self.longitude = stop.longitude
            self.dwellMinutes = stop.dwellMinutes
        }

        func toTrainStop() -> TrainStop {
            TrainStop(
                code: code,
                label: label,
                theoricDate: theoricDate,
                realDate: realDate,
                isDelayed: isDelayed,
                delayMinutes: delayMinutes,
                latitude: latitude,
                longitude: longitude,
                dwellMinutes: dwellMinutes
            )
        }
    }

    let portalKindRaw: String
    let trainLabel: String
    let savedAt: Date
    let stops: [CachedStop]

    static let defaultsKey = "railbar.cachedRoute.v1"
    static let maxAgeSeconds: TimeInterval = 6 * 3600

    static func save(
        portalKind: SNCFPortalKind,
        trainLabel: String,
        stops: [TrainStop],
        now: Date = Date(),
        defaults: UserDefaults = .standard
    ) {
        guard !stops.isEmpty else { return }
        let payload = CachedRoute(
            portalKindRaw: portalKind.rawValue,
            trainLabel: trainLabel,
            savedAt: now,
            stops: stops.map(CachedStop.init(from:))
        )
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: defaultsKey)
        }
    }

    static func load(
        for portalKind: SNCFPortalKind,
        now: Date = Date(),
        defaults: UserDefaults = .standard
    ) -> (trainLabel: String, stops: [TrainStop])? {
        guard let data = defaults.data(forKey: defaultsKey),
              let cached = try? JSONDecoder().decode(CachedRoute.self, from: data),
              cached.portalKindRaw == portalKind.rawValue,
              !cached.stops.isEmpty,
              now.timeIntervalSince(cached.savedAt) >= 0,
              now.timeIntervalSince(cached.savedAt) <= maxAgeSeconds else {
            return nil
        }
        return (cached.trainLabel, cached.stops.map { $0.toTrainStop() })
    }
}
