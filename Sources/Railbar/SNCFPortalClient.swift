import Foundation

enum SNCFPortalError: Error, Sendable {
    case notOnTrainWiFi
    case invalidResponse
    case invalidDossier
}

struct SNCFPortalClient: Sendable {
    private let session: URLSession
    private let portals: [SNCFPortalKind] = [.intercites, .tgv, .ouigo]

    init(timeout: TimeInterval = 3.5) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 1.0
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    func fetchSnapshot() async throws -> TrainSnapshot {
        // 1. Direct URLSession attempt (fast path when no VPN intercepts local DNS)
        for portal in portals {
            if let snapshot = await fetchDirect(portal: portal) {
                return snapshot
            }
        }

        // 2. Wi-Fi interface fallback (works even when a VPN is active on utun*)
        if let wifiDNS = Self.wifiDHCPServerIP() {
            for portal in portals {
                if let localIP = Self.resolveViaLocalDNS(host: portal.host, dnsServer: wifiDNS),
                   Self.isPrivateIPv4(localIP),
                   let snapshot = await fetchViaWiFiInterface(portal: portal, ip: localIP) {
                    return snapshot
                }
            }
        }

        throw SNCFPortalError.notOnTrainWiFi
    }

    /// Fallback dossier lookup via the onboard portal (`POST /router/api/connection/activate`).
    func fetchTicket(reference: String, lastName: String) async throws -> TravelTicketInfo {
        let cleanRef = reference.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanName = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanRef.count == 6,
              cleanRef.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              !cleanName.isEmpty else {
            throw SNCFPortalError.invalidDossier
        }

        let payload: [String: Any] = [
            "reference": cleanRef,
            "name": cleanName,
            "without21NetConnection": true
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            throw SNCFPortalError.invalidResponse
        }

        // 1. Direct URLSession attempt
        for portal in portals {
            if let data = await postDirect(portal: portal, path: "connection/activate", body: body),
               let info = TravelTicketInfo.parse(from: data, reference: cleanRef) {
                return info
            }
        }

        // 2. Wi-Fi interface fallback (VPN-safe)
        if let wifiDNS = Self.wifiDHCPServerIP() {
            for portal in portals {
                if let localIP = Self.resolveViaLocalDNS(host: portal.host, dnsServer: wifiDNS),
                   Self.isPrivateIPv4(localIP),
                   let data = await postCurl(host: portal.host, ip: localIP, path: "connection/activate", body: body),
                   let info = TravelTicketInfo.parse(from: data, reference: cleanRef) {
                    return info
                }
            }
        }

        throw SNCFPortalError.invalidDossier
    }

    // MARK: - Auxiliary Onboard Endpoints (Graph, Coverage, Station Trainboard)

    func fetchRouteGraph(portal: SNCFPortalKind) async -> [RouteCoordinate] {
        guard let data = await fetchRawData(portal: portal, path: "train/graph") else { return [] }
        return TrainGraphParser.parse(from: data)
    }

    func fetchCoverage(portal: SNCFPortalKind, fallbackQuality: Int?) async -> CoverageSummary? {
        if let data = await fetchRawData(portal: portal, path: "train/coverage"),
           let summary = CoverageSummary.parse(from: data, fallbackQuality: fallbackQuality) {
            return summary
        }
        guard let q = fallbackQuality else { return nil }
        return CoverageSummary(upcomingLevels: [min(max(q, 0), 5)], nextWeakZoneMinutes: q <= 1 ? 0 : nil)
    }

    func fetchTrainboard(portal: SNCFPortalKind, stationCode: String) async -> [StationDeparture] {
        let cleanCode = stationCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCode.isEmpty,
              cleanCode.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }),
              let data = await fetchRawData(portal: portal, path: "information/trainboard/\(cleanCode)") else {
            return []
        }
        return StationDeparture.parse(from: data)
    }

    func fetchOnboardServices(portal: SNCFPortalKind, destinationCode: String?) async -> OnboardServicesInfo {
        async let barData: Data? = (portal == .tgv) ? fetchRawData(portal: portal, path: "bar/attendance") : nil
        async let barMenuData: Data? = {
            switch portal {
            case .tgv:
                if let d = await fetchRawData(portal: portal, path: "bar/menu") { return d }
                if let d = await fetchRawData(portal: portal, path: "bar/products") { return d }
                return await fetchRawData(portal: portal, path: "food/catalog")
            case .intercites:
                return await fetchRawData(portal: portal, path: "food/catalog")
            case .ouigo:
                return nil
            }
        }()
        async let trolleyData: Data? = (portal == .intercites) ? fetchRawData(portal: portal, path: "food/trolley/position") : nil
        async let poiData = fetchRawData(portal: portal, path: "poi")
        async let weatherData: Data? = {
            guard let code = destinationCode?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !code.isEmpty,
                  code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else {
                return nil
            }
            return await fetchRawData(portal: portal, path: "weather/\(code)")
        }()

        let (bData, mData, tData, pData, wData) = await (barData, barMenuData, trolleyData, poiData, weatherData)

        return OnboardServicesInfo(
            bar: bData.flatMap { BarAttendanceInfo.parse(from: $0) },
            barMenu: mData.map { BarMenuItem.parse(from: $0) } ?? [],
            trolley: tData.flatMap { FoodTrolleyInfo.parse(from: $0) },
            weather: wData.flatMap { DestinationWeather.parse(from: $0) },
            nearbyPOI: pData.flatMap { NearbyPOI.parse(from: $0) }
        )
    }

    private func fetchRawData(portal: SNCFPortalKind, path: String) async -> Data? {
        if let url = URL(string: "https://\(portal.host)/router/api/\(path)") {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let (data, response) = try? await session.data(for: request),
               let http = response as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               !data.isEmpty,
               data.count <= 2_097_152 {
                return data
            }
        }

        if let wifiDNS = Self.wifiDHCPServerIP(),
           let localIP = Self.resolveViaLocalDNS(host: portal.host, dnsServer: wifiDNS),
           Self.isPrivateIPv4(localIP) {
            return await Task.detached(priority: .utility) {
                Self.runCommand(
                    "/usr/bin/curl",
                    arguments: [
                        "-sk",
                        "-m", "3",
                        "--max-filesize", "2097152",
                        "--proto", "=https",
                        "--interface", "en0",
                        "--resolve", "\(portal.host):443:\(localIP)",
                        "--",
                        "https://\(portal.host)/router/api/\(path)"
                    ]
                )
            }.value
        }

        return nil
    }

    private func postDirect(portal: SNCFPortalKind, path: String, body: Data) async -> Data? {
        guard let url = URL(string: "https://\(portal.host)/router/api/\(path)") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  data.count <= 2_097_152 else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    private func postCurl(host: String, ip: String, path: String, body: Data) async -> Data? {
        return await Task.detached(priority: .utility) {
            Self.runCommand(
                "/usr/bin/curl",
                arguments: [
                    "-sk",
                    "-m", "4",
                    "--max-filesize", "2097152",
                    "--proto", "=https",
                    "--interface", "en0",
                    "--resolve", "\(host):443:\(ip)",
                    "-X", "POST",
                    "-H", "Content-Type: application/json",
                    "-H", "Accept: application/json",
                    "--data-binary", "@-",
                    "--",
                    "https://\(host)/router/api/\(path)"
                ],
                stdinData: body
            )
        }.value
    }

    // MARK: - Direct Path

    private func fetchDirect(portal: SNCFPortalKind) async -> TrainSnapshot? {
        guard let baseURL = URL(string: "https://\(portal.host)/router/api") else { return nil }

        async let gpsResult = fetchOptionalDirect(TrainGPSResponse.self, baseURL: baseURL, path: "train/gps")
        async let detailsResult = fetchOptionalDirect(TrainDetailsResponse.self, baseURL: baseURL, path: "train/details")
        async let connResult = fetchOptionalDirect(ConnectionStatusResponse.self, baseURL: baseURL, path: "connection/status")
        async let statsResult = fetchOptionalDirect(ConnectionStatisticsResponse.self, baseURL: baseURL, path: "connection/statistics")

        let (gps, details, conn, stats) = await (gpsResult, detailsResult, connResult, statsResult)
        guard gps != nil || details != nil else { return nil }

        return TrainSnapshot.build(gps: gps, details: details, connection: conn, statistics: stats, portalKind: portal)
    }

    private func fetchOptionalDirect<T: Decodable>(_ type: T.Type, baseURL: URL, path: String) async -> T? {
        let url = baseURL.appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  data.count <= 2_097_152 else {
                return nil
            }
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            return nil
        }
    }

    // MARK: - Wi-Fi Interface Fallback (VPN-safe)

    private func fetchViaWiFiInterface(portal: SNCFPortalKind, ip: String) async -> TrainSnapshot? {
        async let gpsResult = fetchOptionalCurl(TrainGPSResponse.self, host: portal.host, ip: ip, path: "train/gps")
        async let detailsResult = fetchOptionalCurl(TrainDetailsResponse.self, host: portal.host, ip: ip, path: "train/details")
        async let connResult = fetchOptionalCurl(ConnectionStatusResponse.self, host: portal.host, ip: ip, path: "connection/status")
        async let statsResult = fetchOptionalCurl(ConnectionStatisticsResponse.self, host: portal.host, ip: ip, path: "connection/statistics")

        let (gps, details, conn, stats) = await (gpsResult, detailsResult, connResult, statsResult)
        guard gps != nil || details != nil else { return nil }

        return TrainSnapshot.build(gps: gps, details: details, connection: conn, statistics: stats, portalKind: portal)
    }

    private func fetchOptionalCurl<T: Decodable & Sendable>(
        _ type: T.Type,
        host: String,
        ip: String,
        path: String
    ) async -> T? {
        await Task.detached(priority: .utility) {
            let output = Self.runCommand(
                "/usr/bin/curl",
                arguments: [
                    "-sk",
                    "-m", "3",
                    "--max-filesize", "2097152",
                    "--proto", "=https",
                    "--interface", "en0",
                    "--resolve", "\(host):443:\(ip)",
                    "--",
                    "https://\(host)/router/api/\(path)"
                ]
            )
            guard let data = output, !data.isEmpty else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }.value
    }

    // MARK: - Local Wi-Fi DNS Discovery

    private static func wifiDHCPServerIP() -> String? {
        guard let data = runCommand("/usr/sbin/ipconfig", arguments: ["getpacket", "en0"]),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }

        for line in text.split(separator: "\n") {
            if line.contains("domain_name_server") || line.contains("router") {
                if let start = line.firstIndex(of: "{"),
                   let end = line.firstIndex(of: "}") {
                    let inner = line[line.index(after: start)..<end]
                    let firstIP = inner.split(separator: ",").first?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if let firstIP, isPrivateIPv4(firstIP) {
                        return firstIP
                    }
                }
            }
        }
        return nil
    }

    private static func resolveViaLocalDNS(host: String, dnsServer: String) -> String? {
        guard let data = runCommand(
            "/usr/bin/dig",
            arguments: ["+short", "+time=2", "+tries=1", "@\(dnsServer)", host]
        ), let text = String(data: data, encoding: .utf8) else {
            return nil
        }

        for line in text.split(separator: "\n") {
            let candidate = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if isPrivateIPv4(candidate) {
                return candidate
            }
        }
        return nil
    }

    static func isPrivateIPv4(_ ip: String) -> Bool {
        guard ip.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return false }
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        return false
    }

    private static func runCommand(
        _ executable: String,
        arguments: [String],
        stdinData: Data? = nil
    ) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        var stdinPipe: Pipe?
        if stdinData != nil {
            let pipe = Pipe()
            process.standardInput = pipe
            stdinPipe = pipe
        }

        do {
            try process.run()
            if let stdinData, let stdinPipe {
                stdinPipe.fileHandleForWriting.write(stdinData)
                try? stdinPipe.fileHandleForWriting.close()
            }
            // Drain stdout before waiting to avoid pipe buffer deadlocks on large responses.
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0, data.count <= 2_097_152 else { return nil }
            return data
        } catch {
            return nil
        }
    }
}
