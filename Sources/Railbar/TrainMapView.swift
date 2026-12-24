import SwiftUI

/// Dark obsidian telemetry rail map rendered natively on Canvas (works 100% offline on train Wi-Fi).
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

            // Subtle telemetry coordinate grid
            let gridColor = Color.white.opacity(0.045)
            for i in 1..<4 {
                let y = h * CGFloat(i) / 4.0
                let line = Path { p in
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: w, y: y))
                }
                ctx.stroke(line, with: .color(gridColor), lineWidth: 0.75)
            }
            for i in 1..<6 {
                let x = w * CGFloat(i) / 6.0
                let line = Path { p in
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: h))
                }
                ctx.stroke(line, with: .color(gridColor), lineWidth: 0.75)
            }

            let track = effectiveTrack
            var allPoints = track
            if let lat = snapshot.latitude, let lon = snapshot.longitude {
                allPoints.append(RouteCoordinate(latitude: lat, longitude: lon))
            }

            guard allPoints.count >= 2 else {
                // Clean placeholder schematic line when no GPS coordinates exist (e.g. offline Calendar mode)
                let fallbackLine = Path { p in
                    p.move(to: CGPoint(x: 24, y: h * 0.56))
                    p.addCurve(
                        to: CGPoint(x: w - 24, y: h * 0.44),
                        control1: CGPoint(x: w * 0.36, y: h * 0.32),
                        control2: CGPoint(x: w * 0.68, y: h * 0.72)
                    )
                }
                ctx.stroke(fallbackLine, with: .color(Color.white.opacity(0.16)), lineWidth: 2)
                return
            }

            let lats = allPoints.map(\.latitude)
            let lons = allPoints.map(\.longitude)
            let minLat = lats.min()!
            let maxLat = lats.max()!
            let minLon = lons.min()!
            let maxLon = lons.max()!

            // Mercator-like cosine correction for France latitude (~46°)
            let midLatRad = ((minLat + maxLat) * 0.5) * .pi / 180.0
            let lonScale = cos(midLatRad)

            let spanLon = max((maxLon - minLon) * lonScale, 0.05)
            let spanLat = max(maxLat - minLat, 0.05)

            let padX: CGFloat = 20
            let padY: CGFloat = 18
            let usableW = max(1, w - padX * 2)
            let usableH = max(1, h - padY * 2)
            let scale = min(usableW / CGFloat(spanLon), usableH / CGFloat(spanLat))

            let drawnW = CGFloat(spanLon) * scale
            let drawnH = CGFloat(spanLat) * scale
            let offsetX = (w - drawnW) / 2.0
            let offsetY = (h - drawnH) / 2.0

            func project(_ coord: RouteCoordinate) -> CGPoint {
                let x = offsetX + CGFloat((coord.longitude - minLon) * lonScale) * scale
                let y = offsetY + drawnH - CGFloat(coord.latitude - minLat) * scale
                return CGPoint(x: x, y: y)
            }

            // 1. Full rail line (dim track)
            if track.count >= 2 {
                let fullPath = Path { p in
                    for (idx, c) in track.enumerated() {
                        let pt = project(c)
                        if idx == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
                ctx.stroke(
                    fullPath,
                    with: .color(Color.white.opacity(0.18)),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
                )

                // Traveled portion glow
                let splitIndex = max(1, min(track.count - 1, Int(Double(track.count - 1) * snapshot.progressFraction)))
                let traveledPath = Path { p in
                    for idx in 0...splitIndex {
                        let pt = project(track[idx])
                        if idx == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
                ctx.stroke(
                    traveledPath,
                    with: .color(accent.opacity(0.85)),
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                )
            }

            // 2. Station nodes
            for stop in snapshot.stops {
                guard let lat = stop.latitude, let lon = stop.longitude else { continue }
                let pt = project(RouteCoordinate(latitude: lat, longitude: lon))
                let isPersonalDest = (personalDestinationCode != nil && stop.code == personalDestinationCode)
                let radius: CGFloat = isPersonalDest ? 3.5 : 2.2
                let rect = CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2)
                ctx.fill(
                    Path(ellipseIn: rect),
                    with: .color(isPersonalDest ? accent : Color.white.opacity(0.55))
                )
            }

            // 3. Live GPS train beacon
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
                let halo = CGRect(x: pt.x - 9, y: pt.y - 9, width: 18, height: 18)
                ctx.fill(Path(ellipseIn: halo), with: .color(accent.opacity(0.28)))

                let dot = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
                ctx.fill(Path(ellipseIn: dot), with: .color(.white))
                ctx.stroke(Path(ellipseIn: dot), with: .color(accent), lineWidth: 2)
            }
        }
    }
}
