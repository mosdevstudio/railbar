import Foundation
import AppKit

struct AppUpdateInfo: Sendable, Equatable {
    let version: String
    let downloadURL: URL
    let releasePageURL: URL
}

/// Lightweight, zero-dependency GitHub Releases update checker (checks once every 24h or on demand).
actor UpdateChecker {
    private let latestReleaseAPI = URL(string: "https://api.github.com/repos/mosdevstudio/railbar/releases/latest")!
    private let session: URLSession
    private var lastCheckedAt: Date?

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        self.session = URLSession(configuration: config)
    }

    func checkIfNeeded(currentVersion: String, force: Bool = false) async -> AppUpdateInfo? {
        if !force, let last = lastCheckedAt, Date().timeIntervalSince(last) < 24 * 3600 {
            return nil
        }
        lastCheckedAt = Date()

        var request = URLRequest(url: latestReleaseAPI)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Railbar/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  data.count <= 512_000 else {
                return nil
            }
            return Self.parseUpdate(from: data, currentVersion: currentVersion)
        } catch {
            return nil
        }
    }

    static func parseUpdate(from data: Data, currentVersion: String) -> AppUpdateInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = root["tag_name"] as? String else {
            return nil
        }

        let remoteVersion = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        guard isVersion(remoteVersion, newerThan: currentVersion) else {
            return nil
        }

        let htmlURLString = (root["html_url"] as? String) ?? "https://github.com/mosdevstudio/railbar/releases/latest"
        guard let releaseURL = URL(string: htmlURLString),
              releaseURL.scheme == "https",
              releaseURL.host == "github.com",
              releaseURL.path.hasPrefix("/mosdevstudio/railbar/") else {
            return nil
        }

        var dmgURL: URL = releaseURL
        if let assets = root["assets"] as? [[String: Any]] {
            for asset in assets {
                if let name = asset["name"] as? String,
                   name.lowercased().hasSuffix(".dmg"),
                   let raw = asset["browser_download_url"] as? String,
                   let url = URL(string: raw),
                   url.scheme == "https",
                   url.host == "github.com",
                   url.path.hasPrefix("/mosdevstudio/railbar/") {
                    dmgURL = url
                    break
                }
            }
        }

        return AppUpdateInfo(version: remoteVersion, downloadURL: dmgURL, releasePageURL: releaseURL)
    }

    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let a = candidate.split(separator: ".").compactMap { Int($0) }
        let b = current.split(separator: ".").compactMap { Int($0) }
        guard !a.isEmpty, !b.isEmpty else { return false }
        let maxCount = max(a.count, b.count)
        for i in 0..<maxCount {
            let va = i < a.count ? a[i] : 0
            let vb = i < b.count ? b[i] : 0
            if va != vb { return va > vb }
        }
        return false
    }
}
