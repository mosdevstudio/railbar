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
        self.latitude = latitude
        self.longitude = longitude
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
        let coords = try c.decodeIfPresent(Coordinates.self, forKey: .coordinates)
        self.latitude = coords?.latitude?.value
        self.longitude = coords?.longitude?.value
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
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: raw) {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return f.string(from: d)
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

struct NearbyPOI: Sendable, Equatable {
    let name: String
    let category: String?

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
        return NearbyPOI(name: name, category: cat)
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
                latitude: stop.latitude,
                longitude: stop.longitude,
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
            latitude: latitude,
            longitude: longitude,
            heading: heading,
            stops: updatedStops,
            nextStopIndex: nextStopIndex,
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
}
