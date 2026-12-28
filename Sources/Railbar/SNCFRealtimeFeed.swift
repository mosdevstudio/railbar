import Foundation

struct RealtimeDelayInfo: Sendable, Equatable {
    let trainNumber: String
    let delayMinutes: Int
    let updatedAt: Date
}

/// Zero-dependency GTFS-RT Protobuf reader for the official public SNCF Voyageurs real-time feed
/// (`https://proxy.transport.data.gouv.fr/resource/sncf-gtfs-rt-trip-updates`).
actor SNCFRealtimeFeed {
    private let feedURL = URL(string: "https://proxy.transport.data.gouv.fr/resource/sncf-gtfs-rt-trip-updates")!
    private let session: URLSession
    private var cachedData: Data?
    private var cachedAt: Date?
    private var inFlightFetch: Task<Data?, Never>?
    private let cacheTTL: TimeInterval = 90
    private let staleCacheMaxAge: TimeInterval = 900

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: config)
    }

    func fetchDelay(forTrainNumber trainNumber: String) async -> RealtimeDelayInfo? {
        guard !trainNumber.isEmpty else { return nil }
        guard let data = await loadFeedData() else { return nil }
        guard let delaySeconds = GTFSRealtimeParser.delaySeconds(forTrainNumber: trainNumber, in: data) else {
            return nil
        }
        return RealtimeDelayInfo(
            trainNumber: trainNumber,
            delayMinutes: max(0, Int((Double(delaySeconds) / 60.0).rounded())),
            updatedAt: Date()
        )
    }

    private func loadFeedData() async -> Data? {
        if let cachedData, let cachedAt, Date().timeIntervalSince(cachedAt) < cacheTTL {
            return cachedData
        }
        if let inFlightFetch {
            return await inFlightFetch.value
        }

        let url = feedURL
        let session = self.session
        let task = Task<Data?, Never> {
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode),
                      !data.isEmpty,
                      data.count <= 15_000_000 else {
                    return nil
                }
                return data
            } catch {
                return nil
            }
        }
        inFlightFetch = task
        let fetched = await task.value
        inFlightFetch = nil

        if let fetched {
            cachedData = fetched
            cachedAt = Date()
            return fetched
        }
        if let cachedData, let cachedAt, Date().timeIntervalSince(cachedAt) < staleCacheMaxAge {
            return cachedData
        }
        return nil
    }
}

// MARK: - Minimal GTFS-RT Protobuf Wire Parser

enum GTFSRealtimeParser {
    /// Parses a GTFS-RT `FeedMessage` binary buffer and returns the latest arrival/departure delay (in seconds)
    /// for the matching SNCF train number (e.g. "4665" matching trip_id "OCESN4665F1187_...").
    static func delaySeconds(forTrainNumber trainNumber: String, in data: Data) -> Int? {
        let bytes = [UInt8](data)
        var offset = 0
        var bestDelay: Int?

        while offset < bytes.count {
            guard let (fieldNumber, wireType) = readTag(bytes, &offset) else { break }
            if fieldNumber == 2, wireType == 2 { // FeedMessage.entity (repeated FeedEntity)
                guard let entityBytes = readLengthDelimited(bytes, &offset) else { break }
                if let delay = parseFeedEntity(entityBytes, trainNumber: trainNumber) {
                    if let current = bestDelay {
                        bestDelay = max(current, delay)
                    } else {
                        bestDelay = delay
                    }
                }
            } else {
                guard skipField(bytes, &offset, wireType: wireType) else { break }
            }
        }
        return bestDelay
    }

    private static func parseFeedEntity(_ bytes: ArraySlice<UInt8>, trainNumber: String) -> Int? {
        var offset = bytes.startIndex
        while offset < bytes.endIndex {
            guard let (fieldNumber, wireType) = readTag(bytes, &offset) else { break }
            if fieldNumber == 3, wireType == 2 { // FeedEntity.trip_update (TripUpdate)
                guard let updateBytes = readLengthDelimited(bytes, &offset) else { break }
                return parseTripUpdate(updateBytes, trainNumber: trainNumber)
            } else {
                guard skipField(bytes, &offset, wireType: wireType) else { break }
            }
        }
        return nil
    }

    private static func parseTripUpdate(_ bytes: ArraySlice<UInt8>, trainNumber: String) -> Int? {
        var offset = bytes.startIndex
        var matchedTrip = false
        var latestDelay: Int?

        while offset < bytes.endIndex {
            guard let (fieldNumber, wireType) = readTag(bytes, &offset) else { break }
            if fieldNumber == 1, wireType == 2 { // TripUpdate.trip (TripDescriptor)
                guard let tripBytes = readLengthDelimited(bytes, &offset) else { break }
                if let tripId = parseTripId(tripBytes), matchesTrainId(tripId, trainNumber: trainNumber) {
                    matchedTrip = true
                } else {
                    return nil
                }
            } else if fieldNumber == 2, wireType == 2 { // TripUpdate.stop_time_update
                guard let stuBytes = readLengthDelimited(bytes, &offset) else { break }
                if matchedTrip, let delay = parseStopTimeUpdateDelay(stuBytes) {
                    latestDelay = max(latestDelay ?? delay, delay)
                }
            } else if fieldNumber == 5, wireType == 0 { // TripUpdate.delay (optional int32)
                guard let val = readVarint(bytes, &offset) else { break }
                if matchedTrip {
                    let delay = Int(Int32(truncatingIfNeeded: val))
                    latestDelay = max(latestDelay ?? delay, delay)
                }
            } else {
                guard skipField(bytes, &offset, wireType: wireType) else { break }
            }
        }
        return matchedTrip ? (latestDelay ?? 0) : nil
    }

    private static func parseTripId(_ bytes: ArraySlice<UInt8>) -> String? {
        var offset = bytes.startIndex
        while offset < bytes.endIndex {
            guard let (fieldNumber, wireType) = readTag(bytes, &offset) else { break }
            if fieldNumber == 1, wireType == 2 { // TripDescriptor.trip_id
                guard let strBytes = readLengthDelimited(bytes, &offset) else { break }
                return String(bytes: strBytes, encoding: .utf8)
            } else {
                guard skipField(bytes, &offset, wireType: wireType) else { break }
            }
        }
        return nil
    }

    private static func parseStopTimeUpdateDelay(_ bytes: ArraySlice<UInt8>) -> Int? {
        var offset = bytes.startIndex
        var arrivalDelay: Int?
        var departureDelay: Int?

        while offset < bytes.endIndex {
            guard let (fieldNumber, wireType) = readTag(bytes, &offset) else { break }
            if fieldNumber == 2, wireType == 2 { // StopTimeUpdate.arrival (StopTimeEvent)
                guard let evBytes = readLengthDelimited(bytes, &offset) else { break }
                arrivalDelay = parseStopTimeEventDelay(evBytes)
            } else if fieldNumber == 3, wireType == 2 { // StopTimeUpdate.departure (StopTimeEvent)
                guard let evBytes = readLengthDelimited(bytes, &offset) else { break }
                departureDelay = parseStopTimeEventDelay(evBytes)
            } else {
                guard skipField(bytes, &offset, wireType: wireType) else { break }
            }
        }
        return arrivalDelay ?? departureDelay
    }

    private static func parseStopTimeEventDelay(_ bytes: ArraySlice<UInt8>) -> Int? {
        var offset = bytes.startIndex
        while offset < bytes.endIndex {
            guard let (fieldNumber, wireType) = readTag(bytes, &offset) else { break }
            if fieldNumber == 1, wireType == 0 { // StopTimeEvent.delay (int32)
                guard let val = readVarint(bytes, &offset) else { break }
                return Int(Int32(truncatingIfNeeded: val))
            } else {
                guard skipField(bytes, &offset, wireType: wireType) else { break }
            }
        }
        return nil
    }

    private static func matchesTrainId(_ tripId: String, trainNumber: String) -> Bool {
        // SNCF trip_ids follow patterns like "OCESN4665F1187_F:IC:..." or "...:4665:..."
        if tripId.contains("SN\(trainNumber)") || tripId.contains(":\(trainNumber):") {
            return true
        }
        // Fallback: trainNumber bounded by non-digits
        guard let range = tripId.range(of: trainNumber) else { return false }
        let beforeOK = range.lowerBound == tripId.startIndex
            || !tripId[tripId.index(before: range.lowerBound)].isNumber
        let afterOK = range.upperBound == tripId.endIndex
            || !tripId[range.upperBound].isNumber
        return beforeOK && afterOK
    }

    // MARK: - Low-level Protobuf Primitives

    private static func readTag(_ bytes: [UInt8], _ offset: inout Int) -> (Int, Int)? {
        guard let raw = readVarint(bytes[offset..<bytes.endIndex], &offset) else { return nil }
        return (Int(raw >> 3), Int(raw & 0x07))
    }

    private static func readTag(_ bytes: ArraySlice<UInt8>, _ offset: inout Int) -> (Int, Int)? {
        guard let raw = readVarint(bytes, &offset) else { return nil }
        return (Int(raw >> 3), Int(raw & 0x07))
    }

    private static func readVarint(_ bytes: ArraySlice<UInt8>, _ offset: inout Int) -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while offset < bytes.endIndex {
            let byte = bytes[offset]
            offset += 1
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 { return result }
            shift += 7
            if shift >= 64 { return nil }
        }
        return nil
    }

    private static func readLengthDelimited(_ bytes: [UInt8], _ offset: inout Int) -> ArraySlice<UInt8>? {
        readLengthDelimited(bytes[bytes.startIndex..<bytes.endIndex], &offset)
    }

    private static func readLengthDelimited(_ bytes: ArraySlice<UInt8>, _ offset: inout Int) -> ArraySlice<UInt8>? {
        guard let len = readVarint(bytes, &offset),
              let count = Int(exactly: len),
              count >= 0,
              count <= bytes.endIndex - offset else { return nil }
        let slice = bytes[offset..<(offset + count)]
        offset += count
        return slice
    }

    private static func skipField(_ bytes: [UInt8], _ offset: inout Int, wireType: Int) -> Bool {
        skipField(bytes[bytes.startIndex..<bytes.endIndex], &offset, wireType: wireType)
    }

    private static func skipField(_ bytes: ArraySlice<UInt8>, _ offset: inout Int, wireType: Int) -> Bool {
        switch wireType {
        case 0:
            return readVarint(bytes, &offset) != nil
        case 1:
            guard offset + 8 <= bytes.endIndex else { return false }
            offset += 8
            return true
        case 2:
            return readLengthDelimited(bytes, &offset) != nil
        case 5:
            guard offset + 4 <= bytes.endIndex else { return false }
            offset += 4
            return true
        default:
            return false
        }
    }
}
