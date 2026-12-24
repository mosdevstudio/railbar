import SwiftUI

/// Offline native Canvas telemetry rail map with Metropolitan France coastline,
/// live rail corridor, station labels, and GPS beacon.
struct TrainMapView: View {
    let snapshot: TrainSnapshot
    let routePoints: [RouteCoordinate]
    let personalDestinationCode: String?
    let accent: Color

    private var effectiveTrack: [RouteCoordinate] {
        if routePoints.count >= 2 { return routePoints }
        return snapshot.stops.compactMap { stop in
            guard let lat = stop.latitude, let lon = stop.longitude else { return nil }
            return RouteCoordinate(latitude: lat, longitude: lon)
        }
    }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height

            // 1. Deep navy-obsidian map backdrop
            ctx.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .color(Color(red: 10 / 255, green: 15 / 255, blue: 26 / 255))
            )

            // Subtle telemetry graticule
            let gridColor = Color.white.opacity(0.04)
            for i in 1..<4 {
                let y = h * CGFloat(i) / 4.0
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: w, y: y))
                ctx.stroke(p, with: .color(gridColor), lineWidth: 0.75)
            }
            for i in 1..<6 {
                let x = w * CGFloat(i) / 6.0
                var p = Path()
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: h))
                ctx.stroke(p, with: .color(gridColor), lineWidth: 0.75)
            }

            let track = effectiveTrack
            var focusPoints = track
            if let lat = snapshot.latitude, let lon = snapshot.longitude {
                focusPoints.append(RouteCoordinate(latitude: lat, longitude: lon))
            }

            // Default view to Metropolitan France if no coordinates are available
            let minLatRaw: Double
            let maxLatRaw: Double
            let minLonRaw: Double
            let maxLonRaw: Double

            if focusPoints.count >= 2 {
                let lats = focusPoints.map(\.latitude)
                let lons = focusPoints.map(\.longitude)
                minLatRaw = lats.min()!
                maxLatRaw = lats.max()!
                minLonRaw = lons.min()!
                maxLonRaw = lons.max()!
            } else {
                minLatRaw = 42.3
                maxLatRaw = 51.1
                minLonRaw = -4.8
                maxLonRaw = 8.2
            }

            let midLat = (minLatRaw + maxLatRaw) * 0.5
            let midLon = (minLonRaw + maxLonRaw) * 0.5
            let lonScale = cos(midLat * .pi / 180.0)

            // Frame route comfortably with geographic breathing room so coastlines stay visible
            let padX: CGFloat = 28
            let padY: CGFloat = 18
            let usableW = max(1, w - padX * 2)
            let usableH = max(1, h - padY * 2)

            let spanLat = max(maxLatRaw - minLatRaw, 2.0) * 1.25
            let spanLonScaled = max((maxLonRaw - minLonRaw) * lonScale, 2.2) * 1.25
            let scale = min(usableW / CGFloat(spanLonScaled), usableH / CGFloat(spanLat))

            func project(_ coord: RouteCoordinate) -> CGPoint {
                let dx = CGFloat((coord.longitude - midLon) * lonScale) * scale
                let dy = CGFloat(coord.latitude - midLat) * scale
                return CGPoint(x: w * 0.5 + dx, y: h * 0.5 - dy)
            }

            // 2. Metropolitan France + Corsica silhouette
            drawPolygon(Self.franceOutline, project: project, in: &ctx)
            drawPolygon(Self.corsicaOutline, project: project, in: &ctx)

            // 3. Subtle reference cities (only when far enough from route stops)
            for hub in Self.referenceHubs {
                let pt = project(hub.coord)
                guard pt.x > 16 && pt.x < w - 16 && pt.y > 10 && pt.y < h - 10 else { continue }
                let dotRect = CGRect(x: pt.x - 1.2, y: pt.y - 1.2, width: 2.4, height: 2.4)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(Color.white.opacity(0.18)))
            }

            // 4. Rail corridor track
            if track.count >= 2 {
                let projectedTrack = track.map(project)
                let fullPath = smoothPath(through: projectedTrack)

                // Soft under-glow
                ctx.stroke(
                    fullPath,
                    with: .color(accent.opacity(0.16)),
                    style: StrokeStyle(lineWidth: 5.0, lineCap: .round, lineJoin: .round)
                )
                // Remaining track
                ctx.stroke(
                    fullPath,
                    with: .color(Color.white.opacity(0.28)),
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round, dash: [3, 3])
                )

                // Traveled segment trimmed directly from fullPath so it stays 100% flush on the track
                let traveledFraction = computeTraveledFraction(
                    projectedTrack: projectedTrack,
                    project: project
                )
                if traveledFraction > 0.005 {
                    let traveledPath = fullPath.trimmedPath(from: 0, to: traveledFraction)
                    ctx.stroke(
                        traveledPath,
                        with: .color(accent.opacity(0.35)),
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
                    )
                    ctx.stroke(
                        traveledPath,
                        with: .color(accent),
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                    )
                }
            }

            // 5. Station dots & compact city labels
            var labeledRects: [CGRect] = []
            let stopCount = snapshot.stops.count
            for (idx, stop) in snapshot.stops.enumerated() {
                guard let lat = stop.latitude, let lon = stop.longitude else { continue }
                let pt = project(RouteCoordinate(latitude: lat, longitude: lon))
                let isOrigin = (idx == 0)
                let isTerminus = (idx == stopCount - 1)
                let isPersonalDest = (personalDestinationCode != nil && stop.code == personalDestinationCode)
                let isKeyStop = isOrigin || isTerminus || isPersonalDest

                let r: CGFloat = isPersonalDest ? 3.5 : (isKeyStop ? 2.8 : 2.0)
                let dotRect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                ctx.fill(
                    Path(ellipseIn: dotRect),
                    with: .color(isPersonalDest ? accent : (isKeyStop ? .white : Color.white.opacity(0.6)))
                )
                if isPersonalDest {
                    ctx.stroke(Path(ellipseIn: dotRect), with: .color(.white), lineWidth: 1.1)
                }

                if isKeyStop {
                    let shortName = Self.shortCityName(stop.label)
                    let text = Text(shortName)
                        .font(.system(size: 8.5, weight: isPersonalDest ? .semibold : .medium))
                        .foregroundStyle(isPersonalDest ? .white : Color.white.opacity(0.78))
                    let resolved = ctx.resolve(text)
                    let textSize = resolved.measure(in: CGSize(width: 110, height: 14))

                    // Place label to the right unless near right edge, then left
                    let placeLeft = (pt.x + 8 + textSize.width > w - 6)
                    let labelX = placeLeft ? (pt.x - 7 - textSize.width) : (pt.x + 7)
                    let labelY = min(max(4, pt.y - textSize.height * 0.5), h - textSize.height - 4)
                    let candidate = CGRect(x: labelX - 2, y: labelY - 1, width: textSize.width + 4, height: textSize.height + 2)

                    if !labeledRects.contains(where: { $0.intersects(candidate) }) {
                        labeledRects.append(candidate)
                        ctx.fill(
                            Path(roundedRect: candidate, cornerRadius: 3),
                            with: .color(Color(red: 10 / 255, green: 15 / 255, blue: 26 / 255).opacity(0.75))
                        )
                        ctx.draw(resolved, at: CGPoint(x: labelX, y: labelY), anchor: .topLeading)
                    }
                }
            }

            // 6. Live GPS train beacon
            let trainPt: CGPoint? = {
                if let lat = snapshot.latitude, let lon = snapshot.longitude {
                    return project(RouteCoordinate(latitude: lat, longitude: lon))
                }
                if track.count >= 2 {
                    let idx = max(0, min(track.count - 1, Int(Double(track.count - 1) * snapshot.progressFraction)))
                    return project(track[idx])
                }
                return nil
            }()

            if let pt = trainPt {
                let outerHalo = CGRect(x: pt.x - 10, y: pt.y - 10, width: 20, height: 20)
                ctx.fill(Path(ellipseIn: outerHalo), with: .color(accent.opacity(0.22)))

                let innerHalo = CGRect(x: pt.x - 6, y: pt.y - 6, width: 12, height: 12)
                ctx.fill(Path(ellipseIn: innerHalo), with: .color(accent.opacity(0.45)))

                let dot = CGRect(x: pt.x - 3.6, y: pt.y - 3.6, width: 7.2, height: 7.2)
                ctx.fill(Path(ellipseIn: dot), with: .color(.white))
                ctx.stroke(Path(ellipseIn: dot), with: .color(accent), lineWidth: 1.8)
            }

            // 7. Subtle GPS coordinates readout in bottom-left corner
            if let lat = snapshot.latitude, let lon = snapshot.longitude {
                let latStr = String(format: "%.2f°%@", abs(lat), lat >= 0 ? "N" : "S")
                let lonStr = String(format: "%.2f°%@", abs(lon), lon >= 0 ? "E" : "W")
                let coordText = Text("\(latStr) · \(lonStr)")
                    .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.38))
                ctx.draw(ctx.resolve(coordText), at: CGPoint(x: 8, y: h - 6), anchor: .bottomLeading)
            }
        }
    }

    // MARK: - Drawing Helpers

    private func drawPolygon(
        _ coords: [RouteCoordinate],
        project: (RouteCoordinate) -> CGPoint,
        in ctx: inout GraphicsContext
    ) {
        guard coords.count >= 3 else { return }
        var path = Path()
        for (idx, c) in coords.enumerated() {
            let pt = project(c)
            if idx == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()

        ctx.fill(
            path,
            with: .color(Color(red: 22 / 255, green: 31 / 255, blue: 49 / 255))
        )
        ctx.stroke(
            path,
            with: .color(Color.white.opacity(0.14)),
            style: StrokeStyle(lineWidth: 0.9, lineJoin: .round)
        )
    }

    private func smoothPath(through points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }
        // If we already have dense GeoJSON points, draw polyline directly
        if points.count > 12 {
            for pt in points.dropFirst() {
                path.addLine(to: pt)
            }
            return path
        }
        // Smooth quadratic curve through midpoints for sparse station coordinates
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(
                x: (points[i].x + points[i + 1].x) * 0.5,
                y: (points[i].y + points[i + 1].y) * 0.5
            )
            path.addQuadCurve(to: mid, control: points[i])
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
    }

    private func computeTraveledFraction(
        projectedTrack: [CGPoint],
        project: (RouteCoordinate) -> CGPoint
    ) -> CGFloat {
        guard projectedTrack.count >= 2 else { return 0 }
        guard let lat = snapshot.latitude, let lon = snapshot.longitude else {
            return CGFloat(max(0, min(1, snapshot.progressFraction)))
        }

        let livePt = project(RouteCoordinate(latitude: lat, longitude: lon))
        var totalLen: CGFloat = 0
        var segLengths: [CGFloat] = []
        for i in 0..<(projectedTrack.count - 1) {
            let len = hypot(projectedTrack[i + 1].x - projectedTrack[i].x,
                            projectedTrack[i + 1].y - projectedTrack[i].y)
            segLengths.append(len)
            totalLen += len
        }
        guard totalLen > 0 else { return CGFloat(max(0, min(1, snapshot.progressFraction))) }

        var bestDist = CGFloat.greatestFiniteMagnitude
        var bestAlong: CGFloat = 0
        var cumulative: CGFloat = 0

        for i in 0..<(projectedTrack.count - 1) {
            let a = projectedTrack[i]
            let b = projectedTrack[i + 1]
            let dx = b.x - a.x
            let dy = b.y - a.y
            let lenSq = dx * dx + dy * dy
            let t: CGFloat = lenSq > 0
                ? max(0, min(1, ((livePt.x - a.x) * dx + (livePt.y - a.y) * dy) / lenSq))
                : 0
            let projX = a.x + dx * t
            let projY = a.y + dy * t
            let d = hypot(livePt.x - projX, livePt.y - projY)
            if d < bestDist {
                bestDist = d
                bestAlong = cumulative + segLengths[i] * t
            }
            cumulative += segLengths[i]
        }

        return max(0, min(1, bestAlong / totalLen))
    }

    private static func shortCityName(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: " Gare de Lyon", with: "")
            .replacingOccurrences(of: " Montparnasse", with: "")
            .replacingOccurrences(of: " Saint-Charles", with: "")
            .replacingOccurrences(of: " Saint-Jean", with: "")
            .replacingOccurrences(of: " Part-Dieu", with: "")
            .replacingOccurrences(of: " Matabiau", with: "")
            .replacingOccurrences(of: " Saint-Roch", with: "")
            .replacingOccurrences(of: " TGV", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? raw : cleaned
    }

    // MARK: - Simplified Metropolitan France & Corsica Polygons (WGS84)

    private struct Hub {
        let name: String
        let coord: RouteCoordinate
    }

    private static let referenceHubs: [Hub] = [
        Hub(name: "Paris", coord: RouteCoordinate(latitude: 48.8566, longitude: 2.3522)),
        Hub(name: "Lyon", coord: RouteCoordinate(latitude: 45.7640, longitude: 4.8357)),
        Hub(name: "Marseille", coord: RouteCoordinate(latitude: 43.2965, longitude: 5.3698)),
        Hub(name: "Bordeaux", coord: RouteCoordinate(latitude: 44.8378, longitude: -0.5792)),
        Hub(name: "Toulouse", coord: RouteCoordinate(latitude: 43.6047, longitude: 1.4442)),
        Hub(name: "Nantes", coord: RouteCoordinate(latitude: 47.2184, longitude: -1.5536)),
        Hub(name: "Lille", coord: RouteCoordinate(latitude: 50.6292, longitude: 3.0573)),
        Hub(name: "Strasbourg", coord: RouteCoordinate(latitude: 48.5734, longitude: 7.7521))
    ]

    private static let franceOutline: [RouteCoordinate] = [
        // North coast (Dunkerque -> Cherbourg -> Brittany)
        RouteCoordinate(latitude: 51.05, longitude: 2.38),
        RouteCoordinate(latitude: 50.96, longitude: 1.85),
        RouteCoordinate(latitude: 50.72, longitude: 1.60),
        RouteCoordinate(latitude: 50.10, longitude: 1.63),
        RouteCoordinate(latitude: 49.49, longitude: 0.11),
        RouteCoordinate(latitude: 49.30, longitude: -0.40),
        RouteCoordinate(latitude: 49.64, longitude: -1.62),
        RouteCoordinate(latitude: 49.68, longitude: -1.94),
        RouteCoordinate(latitude: 48.65, longitude: -1.55),
        RouteCoordinate(latitude: 48.65, longitude: -2.02),
        RouteCoordinate(latitude: 48.80, longitude: -3.45),
        RouteCoordinate(latitude: 48.39, longitude: -4.77),
        // West Atlantic coast (Brittany -> Vendée -> Basque Country)
        RouteCoordinate(latitude: 47.80, longitude: -4.38),
        RouteCoordinate(latitude: 47.55, longitude: -2.95),
        RouteCoordinate(latitude: 47.25, longitude: -2.20),
        RouteCoordinate(latitude: 46.60, longitude: -1.85),
        RouteCoordinate(latitude: 46.16, longitude: -1.15),
        RouteCoordinate(latitude: 45.57, longitude: -1.07),
        RouteCoordinate(latitude: 44.65, longitude: -1.25),
        RouteCoordinate(latitude: 43.48, longitude: -1.56),
        RouteCoordinate(latitude: 43.36, longitude: -1.78),
        // Pyrenees border (West -> East)
        RouteCoordinate(latitude: 43.00, longitude: -0.75),
        RouteCoordinate(latitude: 42.78, longitude: 0.20),
        RouteCoordinate(latitude: 42.68, longitude: 1.10),
        RouteCoordinate(latitude: 42.44, longitude: 1.72),
        RouteCoordinate(latitude: 42.34, longitude: 2.52),
        RouteCoordinate(latitude: 42.44, longitude: 3.17),
        // Mediterranean coast (Perpignan -> Marseille -> Menton)
        RouteCoordinate(latitude: 42.90, longitude: 3.05),
        RouteCoordinate(latitude: 43.35, longitude: 3.50),
        RouteCoordinate(latitude: 43.55, longitude: 4.10),
        RouteCoordinate(latitude: 43.34, longitude: 4.85),
        RouteCoordinate(latitude: 43.29, longitude: 5.37),
        RouteCoordinate(latitude: 43.12, longitude: 5.93),
        RouteCoordinate(latitude: 43.27, longitude: 6.64),
        RouteCoordinate(latitude: 43.55, longitude: 7.02),
        RouteCoordinate(latitude: 43.78, longitude: 7.50),
        // Alps / Jura / Rhine / Northeast border (South -> North)
        RouteCoordinate(latitude: 44.38, longitude: 6.85),
        RouteCoordinate(latitude: 44.85, longitude: 6.72),
        RouteCoordinate(latitude: 45.32, longitude: 7.08),
        RouteCoordinate(latitude: 45.92, longitude: 6.95),
        RouteCoordinate(latitude: 46.20, longitude: 6.15),
        RouteCoordinate(latitude: 46.48, longitude: 6.12),
        RouteCoordinate(latitude: 47.05, longitude: 6.75),
        RouteCoordinate(latitude: 47.56, longitude: 7.58),
        RouteCoordinate(latitude: 48.10, longitude: 7.58),
        RouteCoordinate(latitude: 48.58, longitude: 7.77),
        RouteCoordinate(latitude: 48.97, longitude: 8.23),
        RouteCoordinate(latitude: 49.15, longitude: 7.15),
        RouteCoordinate(latitude: 49.47, longitude: 6.36),
        RouteCoordinate(latitude: 49.55, longitude: 5.82),
        RouteCoordinate(latitude: 49.98, longitude: 4.80),
        RouteCoordinate(latitude: 50.32, longitude: 4.15),
        RouteCoordinate(latitude: 50.65, longitude: 3.25),
        RouteCoordinate(latitude: 50.80, longitude: 2.65)
    ]

    private static let corsicaOutline: [RouteCoordinate] = [
        RouteCoordinate(latitude: 43.00, longitude: 9.40),
        RouteCoordinate(latitude: 42.70, longitude: 9.45),
        RouteCoordinate(latitude: 42.05, longitude: 9.54),
        RouteCoordinate(latitude: 41.39, longitude: 9.20),
        RouteCoordinate(latitude: 41.60, longitude: 8.85),
        RouteCoordinate(latitude: 42.15, longitude: 8.58),
        RouteCoordinate(latitude: 42.58, longitude: 8.75),
        RouteCoordinate(latitude: 42.70, longitude: 9.30)
    ]
}
