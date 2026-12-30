import Foundation
import EventKit

struct ActiveCalendarTrain: Sendable, Equatable {
    let portalKind: SNCFPortalKind
    let trainLabel: String
    let trainNumber: String?
    let originLabel: String
    let destinationLabel: String
    let departureDate: Date
    let arrivalDate: Date
    let seatInfo: CalendarSeatInfo?
}

struct CalendarSeatInfo: Sendable, Equatable {
    let coachNumber: Int?
    let seatNumber: String?
    let travelClass: String?
    let originCode: String?
    let destinationCode: String?
    let eventTitle: String?
}

enum CalendarAccessState: Equatable, Sendable {
    case unknown
    case authorized
    case denied
}

struct CalendarSeatCandidate: Sendable, Equatable {
    let info: CalendarSeatInfo
    let startDate: Date
    let endDate: Date
}

enum CalendarTicketParser {
    /// Extracts coach, seat, class, optional PNR reference, and matching origin/destination stops from a Calendar event.
    static func parse(
        title: String?,
        notes: String?,
        location: String?,
        stops: [TrainStop] = []
    ) -> CalendarSeatInfo? {
        let combined = [title, location, notes]
            .compactMap { $0 }
            .joined(separator: "\n")
        guard !combined.isEmpty else { return nil }

        let coach = firstIntMatch(
            in: combined,
            patterns: [
                #"(?i)\b(?:voiture|voit\.?|coach|car)\s*[:#n°]?\s*(\d{1,2})\b"#
            ]
        )

        let seat = firstStringMatch(
            in: combined,
            patterns: [
                #"(?i)\b(?:place|pl\.?|si[eè]ge|seat)\s*[:#n°]?\s*(\d{1,3}[A-Z]?)\b"#
            ]
        )

        let travelClass = firstStringMatch(
            in: combined,
            patterns: [
                #"(?i)\b([12])(?:[eè]re|[eè]me|e|st|nd)?\s*classe\b"#,
                #"(?i)\bclasse\s*[:#]?\s*([12])\b"#
            ]
        )

        let (originCode, destCode) = matchStops(in: title ?? combined, fallback: combined, stops: stops)

        guard coach != nil || seat != nil || destCode != nil else { return nil }

        return CalendarSeatInfo(
            coachNumber: coach,
            seatNumber: seat,
            travelClass: travelClass,
            originCode: originCode,
            destinationCode: destCode,
            eventTitle: title
        )
    }

    /// Finds which train stops are mentioned in the Calendar event (title prioritized over notes).
    static func matchStops(
        in primaryText: String,
        fallback: String,
        stops: [TrainStop]
    ) -> (originCode: String?, destinationCode: String?) {
        guard stops.count >= 2 else { return (nil, nil) }

        let primaryMatches = matchedStopIndices(in: primaryText, stops: stops)
        let indices = primaryMatches.count >= 2
            ? primaryMatches
            : (primaryMatches.isEmpty ? matchedStopIndices(in: fallback, stops: stops) : primaryMatches)

        guard !indices.isEmpty else { return (nil, nil) }

        if indices.count >= 2 {
            // Sort by appearance in the train's actual route order
            let ordered = indices.sorted()
            return (stops[ordered.first!].code, stops[ordered.last!].code)
        } else {
            // Only one stop matched: if it's after origin, treat it as the passenger's destination
            let idx = indices[0]
            return idx > 0 ? (nil, stops[idx].code) : (stops[idx].code, nil)
        }
    }

    private static func matchedStopIndices(in text: String, stops: [TrainStop]) -> [Int] {
        let normText = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        var found: [Int] = []
        for (idx, stop) in stops.enumerated() {
            let normLabel = stop.label.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            let cityToken = normLabel
                .split { $0 == " " || $0 == "-" }
                .first
                .map(String.init) ?? ""

            if normText.contains(normLabel) || (cityToken.count >= 4 && normText.contains(cityToken)) {
                found.append(idx)
            }
        }
        return found
    }

    /// Selects the most relevant Calendar ticket when a passenger has split tickets on the same train
    /// (e.g. Montpellier → Toulouse + Toulouse → Bordeaux with a seat change at Toulouse).
    static func selectActiveSeat(
        candidates: [CalendarSeatCandidate],
        stops: [TrainStop],
        nextStopIndex: Int?,
        now: Date = Date()
    ) -> CalendarSeatInfo? {
        guard !candidates.isEmpty else { return nil }
        if candidates.count == 1 { return candidates[0].info }

        func stopIdx(_ code: String?) -> Int? {
            guard let code else { return nil }
            return stops.firstIndex { $0.code.caseInsensitiveCompare(code) == .orderedSame }
        }

        // 1. Prefer the ticket whose physical route segment covers the train's live nextStopIndex
        if let nextIdx = nextStopIndex, !stops.isEmpty {
            let physicallyActive = candidates.filter { cand in
                let orig = stopIdx(cand.info.originCode) ?? 0
                let dest = stopIdx(cand.info.destinationCode) ?? (stops.count - 1)
                if nextIdx == 0 {
                    return orig == 0
                }
                return orig < nextIdx && nextIdx <= dest
            }
            if let match = physicallyActive.first {
                return match.info
            }
        }

        // 2. Fallback to scheduled time overlap
        let sorted = candidates.sorted { a, b in
            let aOngoing = (a.startDate <= now && a.endDate >= now)
            let bOngoing = (b.startDate <= now && b.endDate >= now)
            if aOngoing != bOngoing { return aOngoing }
            return abs(a.startDate.timeIntervalSince(now)) < abs(b.startDate.timeIntervalSince(now))
        }
        return sorted.first?.info
    }

    static func matchesTrain(
        title: String?,
        notes: String?,
        location: String?,
        trainNumber: String?,
        stopLabels: [String]
    ) -> Bool {
        let combined = [title, location, notes]
            .compactMap { $0 }
            .joined(separator: " ")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)

        if let num = trainNumber?.trimmingCharacters(in: .whitespaces), !num.isEmpty, combined.contains(num) {
            return true
        }

        let railKeywords = ["sncf", "tgv", "intercites", "inoui", "ouigo", "train", "voiture"]
        let hasRailKeyword = railKeywords.contains { combined.contains($0) }
        guard hasRailKeyword else { return false }

        if stopLabels.isEmpty { return true }
        return stopLabels.contains { stop in
            let firstWord = stop
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .split(separator: " ")
                .first
                .map(String.init) ?? ""
            return firstWord.count >= 4 && combined.contains(firstWord)
        }
    }

    /// Parses a standalone Calendar event into an active train journey (for offline / 4G mode without train Wi-Fi).
    static func parseStandaloneTrain(
        title: String?,
        notes: String?,
        location: String?,
        startDate: Date,
        endDate: Date
    ) -> ActiveCalendarTrain? {
        guard endDate > startDate else { return nil }
        let combined = [title, location, notes].compactMap { $0 }.joined(separator: "\n")
        let normalized = combined.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)

        let railKeywords = ["sncf", "tgv", "intercites", "inoui", "ouigo", "ter ", "train"]
        guard railKeywords.contains(where: { normalized.contains($0) }) else { return nil }

        let portalKind: SNCFPortalKind = {
            if normalized.contains("ouigo") { return .ouigo }
            if normalized.contains("intercites") { return .intercites }
            return .tgv
        }()

        let trainNumber = firstStringMatch(
            in: combined,
            patterns: [
                #"(?i)\b(?:tgv|inoui|ouigo|intercit[eé]s|ter|train)\s*(?:n°|#)?\s*(\d{3,5})\b"#,
                #"(?i)\bn°\s*(\d{3,5})\b"#
            ]
        )

        let trainLabel: String = {
            if let num = trainNumber {
                return "\(portalKind.rawValue) \(num)"
            }
            return portalKind.rawValue
        }()

        let (originLabel, destLabel) = extractRouteLabels(title: title, location: location, notes: notes)
        let seatInfo = parse(title: title, notes: notes, location: location)

        return ActiveCalendarTrain(
            portalKind: portalKind,
            trainLabel: trainLabel,
            trainNumber: trainNumber,
            originLabel: originLabel,
            destinationLabel: destLabel,
            departureDate: startDate,
            arrivalDate: endDate,
            seatInfo: seatInfo
        )
    }

    private static func extractRouteLabels(title: String?, location: String?, notes: String?) -> (String, String) {
        let candidates = [title, location, notes].compactMap { $0 }
        let separators = [" → ", " -> ", " - ", " – ", " — ", " vers ", " to "]

        for text in candidates {
            for line in text.split(separator: "\n").map(String.init) {
                let cleaned = line
                    .replacingOccurrences(of: #"(?i)^(?:train|tgv|inoui|ouigo|intercit[eé]s|sncf|ter)[^:]*:\s*"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                for sep in separators {
                    if let range = cleaned.range(of: sep, options: .caseInsensitive) {
                        let left = String(cleaned[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let right = String(cleaned[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if left.count >= 3 && right.count >= 3 {
                            return (left, right)
                        }
                    }
                }
            }
        }
        return (L10n.departure, L10n.arrival)
    }

    private static func firstIntMatch(in text: String, patterns: [String]) -> Int? {
        guard let str = firstStringMatch(in: text, patterns: patterns) else { return nil }
        return Int(str)
    }

    private static func firstStringMatch(in text: String, patterns: [String]) -> String? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: range),
                  match.numberOfRanges >= 2,
                  let swiftRange = Range(match.range(at: 1), in: text) else {
                continue
            }
            return String(text[swiftRange])
        }
        return nil
    }
}

enum CalendarLookahead: String, CaseIterable, Identifiable, Sendable {
    case min30
    case hour1
    case hour2
    case hour4
    case sameDay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .min30: return L10n.lookahead30m
        case .hour1: return L10n.lookahead1h
        case .hour2: return L10n.lookahead2h
        case .hour4: return L10n.lookahead4h
        case .sameDay: return L10n.lookaheadSameDay
        }
    }

    func includes(startDate: Date, endDate: Date, now: Date, postArrivalGraceSeconds: TimeInterval = 45 * 60) -> Bool {
        // Keep showing after scheduled arrival to cover delays (45 min default, extendable up to 3h when delayed)
        guard endDate.addingTimeInterval(postArrivalGraceSeconds) >= now else { return false }
        switch self {
        case .min30:
            return startDate.addingTimeInterval(-30 * 60) <= now
        case .hour1:
            return startDate.addingTimeInterval(-60 * 60) <= now
        case .hour2:
            return startDate.addingTimeInterval(-2 * 3600) <= now
        case .hour4:
            return startDate.addingTimeInterval(-4 * 3600) <= now
        case .sameDay:
            let cal = Calendar.current
            return startDate <= now || cal.isDate(startDate, inSameDayAs: now)
        }
    }

    var searchHorizonSeconds: TimeInterval {
        switch self {
        case .min30: return 6 * 3600
        case .hour1: return 6 * 3600
        case .hour2: return 8 * 3600
        case .hour4: return 10 * 3600
        case .sameDay: return 24 * 3600
        }
    }
}

@MainActor
final class CalendarTicketReader {
    private let store = EKEventStore()

    var accessState: CalendarAccessState {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized:
            return .authorized
        case .denied, .restricted:
            return .denied
        case .notDetermined, .writeOnly:
            return .unknown
        @unknown default:
            return .unknown
        }
    }

    func requestAccessAndFindSeat(for snapshot: TrainSnapshot) async -> (CalendarAccessState, CalendarSeatInfo?) {
        let granted: Bool
        if accessState == .authorized {
            granted = true
        } else if accessState == .denied {
            granted = false
        } else {
            granted = await withCheckedContinuation { continuation in
                store.requestFullAccessToEvents { allowed, _ in
                    continuation.resume(returning: allowed)
                }
            }
        }

        guard granted else {
            return (.denied, nil)
        }

        let now = Date()
        let start = now.addingTimeInterval(-6 * 3600)
        let end = now.addingTimeInterval(12 * 3600)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)

        let trainNumber = snapshot.trainLabel
            .split(separator: " ")
            .last
            .map(String.init)
            .flatMap { $0.allSatisfy(\.isNumber) ? $0 : nil }
        let stopLabels = snapshot.stops.map(\.label)

        var candidates: [CalendarSeatCandidate] = []
        for event in events {
            guard CalendarTicketParser.matchesTrain(
                title: event.title,
                notes: event.notes,
                location: event.location,
                trainNumber: trainNumber,
                stopLabels: stopLabels
            ) else {
                continue
            }

            if let info = CalendarTicketParser.parse(
                title: event.title,
                notes: event.notes,
                location: event.location,
                stops: snapshot.stops
            ) {
                candidates.append(CalendarSeatCandidate(
                    info: info,
                    startDate: event.startDate,
                    endDate: event.endDate
                ))
            }
        }

        let selected = CalendarTicketParser.selectActiveSeat(
            candidates: candidates,
            stops: snapshot.stops,
            nextStopIndex: snapshot.nextStopIndex,
            now: now
        )
        return (.authorized, selected)
    }

    /// Finds a train journey currently in progress or upcoming within the user's chosen lookahead window.
    func findActiveTrainWithoutWiFi(
        now: Date = Date(),
        lookahead: CalendarLookahead = .min30,
        postArrivalGraceSeconds: TimeInterval = 3 * 3600
    ) async -> (CalendarAccessState, ActiveCalendarTrain?) {
        guard accessState == .authorized else {
            return (accessState, nil)
        }

        let start = now.addingTimeInterval(-8 * 3600)
        let end = now.addingTimeInterval(lookahead.searchHorizonSeconds)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)

        let activeWindow = events.filter { event in
            lookahead.includes(
                startDate: event.startDate,
                endDate: event.endDate,
                now: now,
                postArrivalGraceSeconds: postArrivalGraceSeconds
            )
        }

        // Prefer an ongoing train over a later same-day train
        let sorted = activeWindow.sorted { a, b in
            let aOngoing = (a.startDate <= now && a.endDate >= now)
            let bOngoing = (b.startDate <= now && b.endDate >= now)
            if aOngoing != bOngoing { return aOngoing }
            return a.startDate < b.startDate
        }

        for event in sorted {
            if let train = CalendarTicketParser.parseStandaloneTrain(
                title: event.title,
                notes: event.notes,
                location: event.location,
                startDate: event.startDate,
                endDate: event.endDate
            ) {
                return (.authorized, train)
            }
        }

        return (.authorized, nil)
    }
}
