import SwiftUI
import SceneKit

/// Real-world SNCF rolling stock specifications (metric meters scaled by 1:10 -> 1 unit = 10 m).
struct RollingStockSpec {
    let coachCount: Int
    let isDuplex: Bool
    let width: CGFloat
    let height: CGFloat
    let coachLength: CGFloat
    let noseLength: CGFloat
    let gangwayGap: CGFloat
    let noseSlopeFactor: CGFloat
    let bodyColor: NSColor
    let roofColor: NSColor
    let doorColor: NSColor
    let stripeColor: NSColor
    let accentColor: NSColor

    static func defaultCoachCount(for kind: SNCFPortalKind, trainLabel: String) -> Int {
        switch kind {
        case .tgv, .ouigo:
            return 8
        case .intercites:
            let digits = trainLabel.split(separator: " ").last.map(String.init) ?? ""
            if digits.count == 4, let prefix = Int(digits.prefix(2)) {
                // Classic Corail / Oxygène 10-coach Intercités lines (Bordeaux-Marseille, POLT, Clermont, Night)
                if [36, 37, 46, 47, 57, 59].contains(prefix) {
                    return 10
                }
                // Coradia Liner 6-coach lines (Nantes-Bordeaux, Nantes-Lyon, Est)
                if [16, 17, 38, 44, 45].contains(prefix) {
                    return 6
                }
            }
            return 6
        }
    }

    static func forKind(_ kind: SNCFPortalKind, trainLabel: String = "", minCoaches: Int = 0) -> RollingStockSpec {
        let baseCount = defaultCoachCount(for: kind, trainLabel: trainLabel)
        switch kind {
        case .tgv:
            // Alstom TGV Euroduplex — SNCF Carmillon livery (tuned for dark UI contrast)
            return RollingStockSpec(
                coachCount: max(baseCount, minCoaches),
                isDuplex: true,
                width: 0.38,
                height: 0.50,
                coachLength: 1.87,
                noseLength: 2.21,
                gangwayGap: 0.05,
                noseSlopeFactor: 0.10,
                bodyColor: NSColor(calibratedRed: 0.44, green: 0.47, blue: 0.53, alpha: 1),
                roofColor: NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.19, alpha: 1),
                doorColor: NSColor(calibratedRed: 0.58, green: 0.06, blue: 0.27, alpha: 1),
                stripeColor: NSColor(calibratedRed: 0.58, green: 0.06, blue: 0.27, alpha: 1),
                accentColor: NSColor(calibratedRed: 59/255, green: 130/255, blue: 246/255, alpha: 1)
            )
        case .ouigo:
            // Alstom TGV Duplex — OUIGO blue & magenta livery
            return RollingStockSpec(
                coachCount: max(baseCount, minCoaches),
                isDuplex: true,
                width: 0.38,
                height: 0.50,
                coachLength: 1.87,
                noseLength: 2.21,
                gangwayGap: 0.05,
                noseSlopeFactor: 0.10,
                bodyColor: NSColor(calibratedRed: 0.05, green: 0.44, blue: 0.66, alpha: 1),
                roofColor: NSColor(calibratedRed: 0.62, green: 0.66, blue: 0.72, alpha: 1),
                doorColor: NSColor(calibratedRed: 0.78, green: 0.05, blue: 0.44, alpha: 1),
                stripeColor: NSColor(calibratedRed: 0.78, green: 0.05, blue: 0.44, alpha: 1),
                accentColor: NSColor(calibratedRed: 229/255, green: 0/255, blue: 125/255, alpha: 1)
            )
        case .intercites:
            // Alstom Coradia Liner / Corail — SNCF Intercités Carmillon livery
            return RollingStockSpec(
                coachCount: max(baseCount, minCoaches),
                isDuplex: false,
                width: 0.37,
                height: 0.44,
                coachLength: 1.62,
                noseLength: 1.95,
                gangwayGap: 0.05,
                noseSlopeFactor: 0.24,
                bodyColor: NSColor(calibratedRed: 0.46, green: 0.49, blue: 0.55, alpha: 1),
                roofColor: NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.20, alpha: 1),
                doorColor: NSColor(calibratedRed: 0.58, green: 0.06, blue: 0.27, alpha: 1),
                stripeColor: NSColor(calibratedRed: 0.85, green: 0.36, blue: 0.08, alpha: 1),
                accentColor: NSColor(calibratedRed: 249/255, green: 115/255, blue: 22/255, alpha: 1)
            )
        }
    }
}

struct Train3DView: NSViewRepresentable {
    let portalKind: SNCFPortalKind
    let trainLabel: String
    let speedKmh: Int
    let coachNumber: Int?
    let seatNumber: String?
    let barCoachNumber: Int?
    let trolleyCoachNumber: Int?
    var trolleyNextCoachNumber: Int? = nil
    var minObservedCoaches: Int = 0
    var reverseOrder: Bool = false

    private var isDoubleConsist: Bool {
        (portalKind == .tgv || portalKind == .ouigo)
            && ((coachNumber ?? 0) >= 11 || (barCoachNumber ?? 0) >= 11)
    }

    private var spec: RollingStockSpec {
        if isDoubleConsist {
            return RollingStockSpec.forKind(portalKind, trainLabel: trainLabel, minCoaches: 8)
        }
        let highest = max(
            minObservedCoaches,
            max(coachNumber ?? 0, max(barCoachNumber ?? 0, max(trolleyCoachNumber ?? 0, trolleyNextCoachNumber ?? 0)))
        )
        return RollingStockSpec.forKind(portalKind, trainLabel: trainLabel, minCoaches: highest)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.isPlaying = true

        context.coordinator.scnView = view
        context.coordinator.rebuildScene(
            in: view,
            portalKind: portalKind,
            spec: spec,
            isDoubleConsist: isDoubleConsist,
            reverseOrder: reverseOrder,
            coachNumber: coachNumber,
            seatNumber: seatNumber,
            barCoachNumber: barCoachNumber,
            trolleyCoachNumber: trolleyCoachNumber,
            trolleyNextCoachNumber: trolleyNextCoachNumber,
            speedKmh: speedKmh
        )

        let pan = NSPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        view.addGestureRecognizer(pan)

        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        let currentSpec = spec
        let currentDouble = isDoubleConsist
        if context.coordinator.currentPortalKind != portalKind
            || context.coordinator.currentCoachCount != currentSpec.coachCount
            || context.coordinator.currentIsDoubleConsist != currentDouble
            || context.coordinator.currentReverseOrder != reverseOrder {
            context.coordinator.rebuildScene(
                in: nsView,
                portalKind: portalKind,
                spec: currentSpec,
                isDoubleConsist: currentDouble,
                reverseOrder: reverseOrder,
                coachNumber: coachNumber,
                seatNumber: seatNumber,
                barCoachNumber: barCoachNumber,
                trolleyCoachNumber: trolleyCoachNumber,
                trolleyNextCoachNumber: trolleyNextCoachNumber,
                speedKmh: speedKmh
            )
        } else {
            context.coordinator.updateMarkers(
                coachNumber: coachNumber,
                seatNumber: seatNumber,
                barCoachNumber: barCoachNumber,
                trolleyCoachNumber: trolleyCoachNumber,
                trolleyNextCoachNumber: trolleyNextCoachNumber,
                spec: currentSpec,
                isDoubleConsist: currentDouble
            )
            context.coordinator.updateSpeed(speedKmh: speedKmh)
        }
    }

    // MARK: - Scene Builder

    fileprivate static func buildScene(
        spec: RollingStockSpec,
        isDoubleConsist: Bool,
        reverseOrder: Bool,
        coordinator: Coordinator
    ) -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = NSColor.clear

        // Camera pivot framed cleanly on the consist
        let cameraPivot = SCNNode()
        cameraPivot.position = SCNVector3(0, 0.28, 0)
        cameraPivot.eulerAngles = SCNVector3(-0.30, 0.34, 0)

        let cameraNode = SCNNode()
        let camera = SCNCamera()
        camera.fieldOfView = 27
        camera.zNear = 0.05
        camera.zFar = 140
        camera.wantsHDR = false // Prevents blown-out white clipping on dark popover
        cameraNode.camera = camera
        let dist: CGFloat = isDoubleConsist ? 10.6 : (spec.isDuplex ? 9.2 : 7.4)
        cameraNode.position = SCNVector3(0, 0, dist)
        cameraPivot.addChildNode(cameraNode)
        scene.rootNode.addChildNode(cameraPivot)
        coordinator.cameraPivot = cameraPivot

        // Balanced 3-point lighting with crisp shading so every bevel & surface reads in 3D
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 280
        ambient.light?.color = NSColor(calibratedRed: 0.78, green: 0.84, blue: 0.94, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 760
        keyLight.light?.color = NSColor(calibratedRed: 1.0, green: 0.98, blue: 0.95, alpha: 1)
        keyLight.position = SCNVector3(5, 9, 7)
        keyLight.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(keyLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.intensity = 240
        fillLight.light?.color = NSColor(calibratedRed: 0.65, green: 0.78, blue: 0.98, alpha: 1)
        fillLight.position = SCNVector3(-7, 3, -6)
        fillLight.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(fillLight)

        // Rails, sleepers, catenary masts & subtle speed lines
        let trackGroup = buildTrack()
        scene.rootNode.addChildNode(trackGroup)
        coordinator.sleeperStrip = trackGroup.childNode(withName: "sleepers", recursively: true)
        coordinator.catenaryStrip = trackGroup.childNode(withName: "catenaryMasts", recursively: true)
        coordinator.speedLinesStrip = trackGroup.childNode(withName: "speedLines", recursively: true)

        // Consist at real SNCF proportions (single set or coupled UM double TGV)
        let trainNode = SCNNode()
        coordinator.coachNodes.removeAll()

        if isDoubleConsist {
            let coachesLen = CGFloat(spec.coachCount) * spec.coachLength
                + CGFloat(spec.coachCount - 1) * spec.gangwayGap
            let fullSetLen = coachesLen + 2 * (spec.noseLength + spec.gangwayGap)
            let couplerGap: CGFloat = 0.14
            let halfOffset = (fullSetLen + couplerGap) / 2.0

            // Default (reverseOrder == false): coach 1 leads at the front (right, direction of travel):
            // Left (rear): 18...11 | Right (front): 8...1
            // Reversed (reverseOrder == true): Left (rear): 1...8 | Right (front): 11...18
            let leftCoaches = reverseOrder
                ? Array(1...spec.coachCount)
                : Array((11...(10 + spec.coachCount)).reversed())
            let rightCoaches = reverseOrder
                ? Array(11...(10 + spec.coachCount))
                : Array((1...spec.coachCount).reversed())

            addTrainSet(
                to: trainNode,
                spec: spec,
                coachNumbers: leftCoaches,
                centerX: -halfOffset,
                coordinator: coordinator
            )
            addTrainSet(
                to: trainNode,
                spec: spec,
                coachNumbers: rightCoaches,
                centerX: halfOffset,
                coordinator: coordinator
            )

            // Scharfenberg coupler bar between the two center power-car noses
            let coupler = SCNNode(geometry: SCNBox(width: couplerGap + 0.12, height: 0.055, length: 0.08, chamferRadius: 0.01))
            coupler.geometry?.firstMaterial = satinMaterial(color: NSColor(calibratedWhite: 0.22, alpha: 1), shininess: 0.4)
            coupler.position = SCNVector3(0, 0.17, 0)
            trainNode.addChildNode(coupler)
        } else {
            // Default: coach 1 at the front (right, direction of travel): N...1 left-to-right
            let ordered = reverseOrder
                ? Array(1...spec.coachCount)
                : Array((1...spec.coachCount).reversed())
            addTrainSet(
                to: trainNode,
                spec: spec,
                coachNumbers: ordered,
                centerX: 0,
                coordinator: coordinator
            )
        }

        let marker = buildSeatBeacon(accent: spec.accentColor)
        marker.isHidden = true
        trainNode.addChildNode(marker)
        coordinator.markerNode = marker

        let barBeacon = buildServiceBadge(
            symbolName: "cup.and.saucer.fill",
            label: "BAR",
            color: NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.04, alpha: 1) // Warm amber gold
        )
        barBeacon.isHidden = true
        trainNode.addChildNode(barBeacon)
        coordinator.barMarkerNode = barBeacon

        let trolleyBeacon = buildServiceBadge(
            symbolName: "cart.fill",
            label: L10n.isFrench ? "CHARIOT" : "TROLLEY",
            color: NSColor(calibratedRed: 0.16, green: 0.78, blue: 0.45, alpha: 1)
        )
        trolleyBeacon.isHidden = true
        trainNode.addChildNode(trolleyBeacon)
        coordinator.trolleyMarkerNode = trolleyBeacon

        scene.rootNode.addChildNode(trainNode)
        return scene
    }

    private static func addTrainSet(
        to parent: SCNNode,
        spec: RollingStockSpec,
        coachNumbers: [Int],
        centerX: CGFloat,
        coordinator: Coordinator
    ) {
        let count = coachNumbers.count
        let totalCoachesLen = CGFloat(count) * spec.coachLength
            + CGFloat(max(0, count - 1)) * spec.gangwayGap
        let startX = centerX - totalCoachesLen / 2.0

        // Rear power car
        let rearCar = buildPowerCar(spec: spec, pointingRight: false)
        rearCar.position = SCNVector3(startX - spec.gangwayGap - spec.noseLength / 2.0, 0.08, 0)
        parent.addChildNode(rearCar)
        parent.addChildNode(buildGangway(at: startX - spec.gangwayGap / 2.0, spec: spec))

        // Front power car
        let frontCar = buildPowerCar(spec: spec, pointingRight: true)
        frontCar.position = SCNVector3(startX + totalCoachesLen + spec.gangwayGap + spec.noseLength / 2.0, 0.08, 0)
        parent.addChildNode(frontCar)
        parent.addChildNode(buildGangway(at: startX + totalCoachesLen + spec.gangwayGap / 2.0, spec: spec))

        for (i, num) in coachNumbers.enumerated() {
            let x = startX + CGFloat(i) * (spec.coachLength + spec.gangwayGap) + spec.coachLength / 2.0
            let coach = buildCoach(number: num, spec: spec)
            coach.position = SCNVector3(x, 0.08, 0)
            parent.addChildNode(coach)
            coordinator.coachNodes[num] = coach

            if i < count - 1 {
                let gapX = x + spec.coachLength / 2.0 + spec.gangwayGap / 2.0
                parent.addChildNode(buildGangway(at: gapX, spec: spec))
                parent.addChildNode(buildBogie(atX: gapX, y: 0.06))
            }
        }
    }

    // MARK: - Power Car (Crisp Aerodynamic Profile + Visible Windshield)

    private static func buildPowerCar(spec: RollingStockSpec, pointingRight: Bool) -> SCNNode {
        let root = SCNNode()
        let halfL = spec.noseLength / 2.0
        let h = spec.height
        let w = spec.width

        // Side-profile Bézier path extruded along Z
        let path = NSBezierPath()
        let slopeStart = halfL * spec.noseSlopeFactor

        path.move(to: NSPoint(x: -halfL, y: 0.03))
        path.line(to: NSPoint(x: -halfL, y: h))
        path.line(to: NSPoint(x: slopeStart, y: h))
        path.curve(
            to: NSPoint(x: halfL, y: 0.13),
            controlPoint1: NSPoint(x: halfL * 0.56, y: h * 0.94),
            controlPoint2: NSPoint(x: halfL * 0.94, y: h * 0.46)
        )
        path.curve(
            to: NSPoint(x: halfL * 0.80, y: 0.02),
            controlPoint1: NSPoint(x: halfL * 1.02, y: 0.05),
            controlPoint2: NSPoint(x: halfL * 0.92, y: 0.02)
        )
        path.line(to: NSPoint(x: -halfL, y: 0.02))
        path.close()

        let shape = SCNShape(path: path, extrusionDepth: w)
        shape.chamferRadius = 0.030
        shape.firstMaterial = satinMaterial(color: spec.bodyColor, shininess: 0.35)

        let body = SCNNode(geometry: shape)
        if !pointingRight {
            body.eulerAngles = SCNVector3(0, CGFloat.pi, 0)
        }
        root.addChildNode(body)

        // Anthracite roof fairing
        let roofLen = spec.noseLength * 0.56
        let roof = SCNNode(geometry: SCNBox(width: roofLen, height: 0.034, length: w * 0.84, chamferRadius: 0.012))
        roof.geometry?.firstMaterial = satinMaterial(color: spec.roofColor, shininess: 0.25)
        roof.position = SCNVector3(pointingRight ? -spec.noseLength * 0.20 : spec.noseLength * 0.20, h + 0.014, 0)
        root.addChildNode(roof)

        // Dark wrap-around cockpit windshield (protrudes cleanly beyond side walls so it's always visible)
        let dir: CGFloat = pointingRight ? 1.0 : -1.0
        let frontWindshield = SCNNode(
            geometry: SCNBox(width: spec.noseLength * 0.24, height: h * 0.28, length: w * 0.88, chamferRadius: 0.025)
        )
        frontWindshield.geometry?.firstMaterial = darkGlassMaterial()
        frontWindshield.position = SCNVector3(dir * spec.noseLength * 0.23, h * 0.68, 0)
        frontWindshield.eulerAngles = SCNVector3(0, 0, dir * -0.48)
        root.addChildNode(frontWindshield)

        // Side cab windows (clearly visible on both sides of the locomotive)
        let sideCabGlass = SCNNode(
            geometry: SCNBox(width: spec.noseLength * 0.22, height: h * 0.24, length: w + 0.022, chamferRadius: 0.012)
        )
        sideCabGlass.geometry?.firstMaterial = darkGlassMaterial()
        sideCabGlass.position = SCNVector3(dir * spec.noseLength * 0.14, h * 0.62, 0)
        root.addChildNode(sideCabGlass)

        // Dark front nose bumper / coupler mask
        let noseMask = SCNNode(
            geometry: SCNBox(width: 0.14, height: 0.11, length: w * 0.78, chamferRadius: 0.025)
        )
        noseMask.geometry?.firstMaterial = satinMaterial(color: NSColor(calibratedWhite: 0.12, alpha: 1), shininess: 0.2)
        noseMask.position = SCNVector3(dir * (halfL * 0.92), 0.10, 0)
        root.addChildNode(noseMask)

        // Livery side stripe (Carmillon / OUIGO / Intercités)
        let stripe = SCNNode(geometry: SCNBox(width: spec.noseLength * 0.48, height: 0.052, length: w + 0.016, chamferRadius: 0.005))
        stripe.geometry?.firstMaterial = satinMaterial(color: spec.stripeColor, shininess: 0.30)
        stripe.position = SCNVector3(-dir * spec.noseLength * 0.22, h * 0.42, 0)
        root.addChildNode(stripe)

        // Lower dark underbody skirt on locomotive
        let skirt = SCNNode(geometry: SCNBox(width: spec.noseLength * 0.84, height: 0.065, length: w + 0.006, chamferRadius: 0.008))
        skirt.geometry?.firstMaterial = satinMaterial(color: NSColor(calibratedWhite: 0.14, alpha: 1), shininess: 0.2)
        skirt.position = SCNVector3(-dir * 0.06, 0.04, 0)
        root.addChildNode(skirt)

        // LED Headlights / Taillights
        let light = SCNNode(geometry: SCNBox(width: 0.036, height: 0.044, length: w * 0.66, chamferRadius: 0.01))
        let lightMat = SCNMaterial()
        let lightCol = pointingRight
            ? NSColor(calibratedRed: 1.0, green: 0.96, blue: 0.84, alpha: 1)
            : NSColor(calibratedRed: 0.92, green: 0.16, blue: 0.20, alpha: 1)
        lightMat.diffuse.contents = lightCol
        lightMat.emission.contents = lightCol
        light.geometry?.firstMaterial = lightMat
        light.position = SCNVector3(dir * (halfL * 0.94), 0.17, 0)
        root.addChildNode(light)

        // Pantograph
        let panto = buildPantograph()
        panto.position = SCNVector3(-dir * spec.noseLength * 0.26, h + 0.028, 0)
        root.addChildNode(panto)

        // Power car bogies
        root.addChildNode(buildBogie(atX: -spec.noseLength * 0.28, y: -0.02))
        root.addChildNode(buildBogie(atX: spec.noseLength * 0.18, y: -0.02))

        return root
    }

    // MARK: - Passenger Coach

    private static func buildCoach(number: Int, spec: RollingStockSpec) -> SCNNode {
        let root = SCNNode()
        root.name = "coach_\(number)"
        let len = spec.coachLength
        let h = spec.height
        let w = spec.width

        // Main metallic hull
        let hull = SCNNode(geometry: SCNBox(width: len, height: h, length: w, chamferRadius: 0.038))
        hull.geometry?.firstMaterial = satinMaterial(color: spec.bodyColor, shininess: 0.35)
        hull.name = "hull_\(number)"
        hull.position = SCNVector3(0, h / 2.0 + 0.02, 0)
        root.addChildNode(hull)

        // Roof + HVAC pod
        let roof = SCNNode(geometry: SCNBox(width: len * 0.97, height: 0.034, length: w * 0.80, chamferRadius: 0.012))
        roof.geometry?.firstMaterial = satinMaterial(color: spec.roofColor, shininess: 0.25)
        roof.name = "roof_\(number)"
        roof.position = SCNVector3(0, h + 0.030, 0)
        root.addChildNode(roof)

        let hvac = SCNNode(geometry: SCNBox(width: len * 0.30, height: 0.026, length: w * 0.52, chamferRadius: 0.008))
        hvac.geometry?.firstMaterial = satinMaterial(color: NSColor(calibratedWhite: 0.20, alpha: 1), shininess: 0.2)
        hvac.position = SCNVector3(0, h + 0.050, 0)
        root.addChildNode(hvac)

        // Window bands (2 decks for TGV/OUIGO Duplex, 1 panoramic deck for Intercités)
        if spec.isDuplex {
            let upper = SCNNode(geometry: SCNBox(width: len * 0.80, height: 0.092, length: w + 0.014, chamferRadius: 0.01))
            upper.geometry?.firstMaterial = darkGlassMaterial()
            upper.position = SCNVector3(0, h * 0.74 + 0.02, 0)
            upper.name = "win_upper_\(number)"
            root.addChildNode(upper)

            let lower = SCNNode(geometry: SCNBox(width: len * 0.70, height: 0.086, length: w + 0.014, chamferRadius: 0.01))
            lower.geometry?.firstMaterial = darkGlassMaterial()
            lower.position = SCNVector3(0, h * 0.33 + 0.02, 0)
            lower.name = "win_lower_\(number)"
            root.addChildNode(lower)
        } else {
            let band = SCNNode(geometry: SCNBox(width: len * 0.80, height: 0.138, length: w + 0.014, chamferRadius: 0.014))
            band.geometry?.firstMaterial = darkGlassMaterial()
            band.position = SCNVector3(0, h * 0.62 + 0.02, 0)
            band.name = "win_upper_\(number)"
            root.addChildNode(band)
        }

        // Authentic SNCF livery doors
        let doorMat = satinMaterial(color: spec.doorColor, shininess: 0.30)
        for side: CGFloat in [-1, 1] {
            let door = SCNNode(geometry: SCNBox(width: 0.11, height: h * 0.76, length: w + 0.012, chamferRadius: 0.008))
            door.geometry?.firstMaterial = doorMat
            door.position = SCNVector3(side * (len * 0.445), h * 0.45 + 0.02, 0)
            root.addChildNode(door)
        }

        // Underbody skirt
        let skirt = SCNNode(geometry: SCNBox(width: len * 0.90, height: 0.06, length: w * 0.86, chamferRadius: 0.008))
        skirt.geometry?.firstMaterial = satinMaterial(color: NSColor(calibratedWhite: 0.14, alpha: 1), shininess: 0.2)
        skirt.position = SCNVector3(0, 0.03, 0)
        root.addChildNode(skirt)

        return root
    }

    private static func buildGangway(at x: CGFloat, spec: RollingStockSpec) -> SCNNode {
        let node = SCNNode(geometry: SCNBox(width: spec.gangwayGap + 0.02, height: spec.height * 0.80, length: spec.width * 0.76, chamferRadius: 0.01))
        node.geometry?.firstMaterial = satinMaterial(color: NSColor(calibratedWhite: 0.10, alpha: 1), shininess: 0.1)
        node.position = SCNVector3(x, spec.height * 0.45 + 0.08, 0)
        return node
    }

    private static func buildBogie(atX x: CGFloat, y: CGFloat) -> SCNNode {
        let bogie = SCNNode()
        bogie.position = SCNVector3(x, y, 0)

        let frame = SCNNode(geometry: SCNBox(width: 0.26, height: 0.042, length: 0.30, chamferRadius: 0.008))
        frame.geometry?.firstMaterial = satinMaterial(color: NSColor(calibratedWhite: 0.14, alpha: 1), shininess: 0.25)
        bogie.addChildNode(frame)

        let wheelGeo = SCNCylinder(radius: 0.044, height: 0.020)
        wheelGeo.firstMaterial = satinMaterial(color: NSColor(calibratedWhite: 0.32, alpha: 1), shininess: 0.5)
        for wx: CGFloat in [-0.085, 0.085] {
            for wz: CGFloat in [-0.14, 0.14] {
                let wheel = SCNNode(geometry: wheelGeo)
                wheel.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
                wheel.position = SCNVector3(wx, -0.020, wz)
                bogie.addChildNode(wheel)
            }
        }
        return bogie
    }

    private static func buildPantograph() -> SCNNode {
        let group = SCNNode()
        let mat = satinMaterial(color: NSColor(calibratedWhite: 0.38, alpha: 1), shininess: 0.5)

        let lower = SCNNode(geometry: SCNBox(width: 0.24, height: 0.012, length: 0.012, chamferRadius: 0.002))
        lower.geometry?.firstMaterial = mat
        lower.position = SCNVector3(-0.04, 0.042, 0)
        lower.eulerAngles = SCNVector3(0, 0, 0.42)
        group.addChildNode(lower)

        let upper = SCNNode(geometry: SCNBox(width: 0.24, height: 0.012, length: 0.012, chamferRadius: 0.002))
        upper.geometry?.firstMaterial = mat
        upper.position = SCNVector3(-0.04, 0.115, 0)
        upper.eulerAngles = SCNVector3(0, 0, -0.38)
        group.addChildNode(upper)

        let head = SCNNode(geometry: SCNBox(width: 0.026, height: 0.010, length: 0.24, chamferRadius: 0.002))
        head.geometry?.firstMaterial = mat
        head.position = SCNVector3(0.055, 0.155, 0)
        group.addChildNode(head)
        return group
    }

    private static func buildTrack() -> SCNNode {
        let group = SCNNode()

        let bed = SCNNode(geometry: SCNBox(width: 34, height: 0.02, length: 0.72, chamferRadius: 0.008))
        let bedMat = SCNMaterial()
        bedMat.diffuse.contents = NSColor(calibratedWhite: 0.22, alpha: 0.28)
        bed.geometry?.firstMaterial = bedMat
        bed.position = SCNVector3(0, -0.012, 0)
        group.addChildNode(bed)

        let railMat = satinMaterial(color: NSColor(calibratedWhite: 0.50, alpha: 0.85), shininess: 0.6)
        for zOffset: CGFloat in [-0.14, 0.14] {
            let rail = SCNNode(geometry: SCNBox(width: 34, height: 0.022, length: 0.018, chamferRadius: 0.004))
            rail.geometry?.firstMaterial = railMat
            rail.position = SCNVector3(0, 0.012, zOffset)
            group.addChildNode(rail)
        }

        let sleepers = SCNNode()
        sleepers.name = "sleepers"
        let tieMat = SCNMaterial()
        tieMat.diffuse.contents = NSColor(calibratedWhite: 0.56, alpha: 0.48)
        let tieGeo = SCNBox(width: 0.08, height: 0.016, length: 0.52, chamferRadius: 0.004)
        tieGeo.firstMaterial = tieMat

        let spacing: CGFloat = 0.42
        for idx in -42...42 {
            let tie = SCNNode(geometry: tieGeo)
            tie.position = SCNVector3(CGFloat(idx) * spacing, 0.0, 0)
            sleepers.addChildNode(tie)
        }
        group.addChildNode(sleepers)

        // Overhead catenary contact wire (static)
        let wireMat = SCNMaterial()
        wireMat.diffuse.contents = NSColor(calibratedWhite: 0.55, alpha: 0.25)
        let wire = SCNNode(geometry: SCNBox(width: 34, height: 0.008, length: 0.008, chamferRadius: 0))
        wire.geometry?.firstMaterial = wireMat
        wire.position = SCNVector3(0, 0.78, 0)
        group.addChildNode(wire)

        // Scrolling catenary masts (strongest real-world visual cue of train velocity)
        let masts = SCNNode()
        masts.name = "catenaryMasts"
        let mastMat = satinMaterial(color: NSColor(calibratedWhite: 0.34, alpha: 0.65), shininess: 0.2)
        let mastSpacing: CGFloat = 4.2
        for idx in -5...5 {
            let mast = SCNNode()
            let pole = SCNNode(geometry: SCNBox(width: 0.045, height: 0.92, length: 0.045, chamferRadius: 0.005))
            pole.geometry?.firstMaterial = mastMat
            pole.position = SCNVector3(0, 0.45, -0.44)
            mast.addChildNode(pole)

            let arm = SCNNode(geometry: SCNBox(width: 0.025, height: 0.025, length: 0.50, chamferRadius: 0.004))
            arm.geometry?.firstMaterial = mastMat
            arm.position = SCNVector3(0, 0.80, -0.20)
            mast.addChildNode(arm)

            mast.position = SCNVector3(CGFloat(idx) * mastSpacing, 0, 0)
            masts.addChildNode(mast)
        }
        group.addChildNode(masts)

        // Subtle air-flow speed streaks behind the train
        let streaks = SCNNode()
        streaks.name = "speedLines"
        let streakMat = SCNMaterial()
        streakMat.diffuse.contents = NSColor(calibratedWhite: 0.85, alpha: 0.16)
        streakMat.emission.contents = NSColor(calibratedWhite: 0.85, alpha: 0.12)
        let streakSpacing: CGFloat = 5.0
        for idx in -4...4 {
            let lineA = SCNNode(geometry: SCNBox(width: 1.1, height: 0.012, length: 0.012, chamferRadius: 0.005))
            lineA.geometry?.firstMaterial = streakMat
            lineA.position = SCNVector3(CGFloat(idx) * streakSpacing, 0.42, -0.65)
            streaks.addChildNode(lineA)

            let lineB = SCNNode(geometry: SCNBox(width: 0.75, height: 0.010, length: 0.010, chamferRadius: 0.005))
            lineB.geometry?.firstMaterial = streakMat
            lineB.position = SCNVector3(CGFloat(idx) * streakSpacing + 2.3, 0.22, -0.85)
            streaks.addChildNode(lineB)
        }
        group.addChildNode(streaks)

        return group
    }

    private static func buildSeatBeacon(accent: NSColor) -> SCNNode {
        let group = SCNNode()

        // Sleek downward pointer with clear breathing room below the "VOUS" / "YOU" badge
        let pin = SCNNode(geometry: SCNCone(topRadius: 0.11, bottomRadius: 0.0, height: 0.22))
        let mat = SCNMaterial()
        mat.lightingModel = .blinn
        mat.diffuse.contents = accent
        mat.emission.contents = accent.withAlphaComponent(0.55)
        pin.geometry?.firstMaterial = mat
        pin.position = SCNVector3(0, 0.06, 0)
        group.addChildNode(pin)

        // Crisp "VOUS" / "YOU" pill badge floating above the arrow with a clean gap
        let labelText = L10n.isFrench ? "VOUS" : "YOU"
        let badgeImage = renderBadgeImage(symbolName: nil, label: labelText, color: accent)
        let aspect = badgeImage.size.width / max(badgeImage.size.height, 1)
        let planeHeight: CGFloat = 0.36
        let plane = SCNPlane(width: planeHeight * aspect, height: planeHeight)
        let badgeMat = SCNMaterial()
        badgeMat.lightingModel = .constant
        badgeMat.diffuse.contents = badgeImage
        badgeMat.isDoubleSided = true
        badgeMat.writesToDepthBuffer = false
        plane.firstMaterial = badgeMat

        let badgeNode = SCNNode(geometry: plane)
        badgeNode.position = SCNVector3(0, 0.48, 0)
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        badgeNode.constraints = [billboard]
        group.addChildNode(badgeNode)

        let up = SCNAction.moveBy(x: 0, y: 0.07, z: 0, duration: 0.85)
        up.timingMode = .easeInEaseOut
        pin.runAction(.repeatForever(.sequence([up, up.reversed()])))
        badgeNode.runAction(.repeatForever(.sequence([up, up.reversed()])))
        return group
    }

    private static func buildServiceBadge(symbolName: String, label: String, color: NSColor) -> SCNNode {
        let group = SCNNode()

        // Thin stem pointing cleanly to the coach roof
        let stem = SCNNode(geometry: SCNCylinder(radius: 0.015, height: 0.22))
        let stemMat = SCNMaterial()
        stemMat.lightingModel = .constant
        stemMat.diffuse.contents = color.withAlphaComponent(0.82)
        stem.geometry?.firstMaterial = stemMat
        stem.position = SCNVector3(0, 0.0, 0)
        group.addChildNode(stem)

        // Larger, bold high-DPI pill badge (icon + label) that always faces the camera
        let badgeImage = renderBadgeImage(symbolName: symbolName, label: label, color: color)
        let aspect = badgeImage.size.width / max(badgeImage.size.height, 1)
        let planeHeight: CGFloat = 0.42
        let plane = SCNPlane(width: planeHeight * aspect, height: planeHeight)
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = badgeImage
        mat.isDoubleSided = true
        mat.writesToDepthBuffer = false
        plane.firstMaterial = mat

        let badgeNode = SCNNode(geometry: plane)
        badgeNode.name = "badgePlane"
        badgeNode.position = SCNVector3(0, 0.29, 0)
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        badgeNode.constraints = [billboard]
        group.addChildNode(badgeNode)

        let up = SCNAction.moveBy(x: 0, y: 0.045, z: 0, duration: 1.1)
        up.timingMode = .easeInEaseOut
        badgeNode.runAction(.repeatForever(.sequence([up, up.reversed()])))

        return group
    }

    private static func renderBadgeImage(symbolName: String?, label: String, color: NSColor) -> NSImage {
        let font = NSFont.systemFont(ofSize: 30, weight: .heavy)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let textSize = (label as NSString).size(withAttributes: attrs)
        let hasIcon = (symbolName != nil)
        let iconSize: CGFloat = hasIcon ? 28 : 0
        let padX: CGFloat = 22
        let gap: CGFloat = hasIcon ? 10 : 0
        let width = ceil(padX * 2 + iconSize + gap + textSize.width)
        let height: CGFloat = 56

        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()

        let rect = NSRect(x: 1.5, y: 1.5, width: width - 3, height: height - 3)
        let path = NSBezierPath(roundedRect: rect, xRadius: height / 2, yRadius: height / 2)
        color.withAlphaComponent(0.95).setFill()
        path.fill()

        NSColor.white.withAlphaComponent(0.45).setStroke()
        path.lineWidth = 2.5
        path.stroke()

        if let symbolName {
            let symConfig = NSImage.SymbolConfiguration(pointSize: 26, weight: .bold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
            if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: label)?
                .withSymbolConfiguration(symConfig) {
                let symRect = NSRect(x: padX, y: (height - iconSize) / 2, width: iconSize, height: iconSize)
                sym.draw(in: symRect)
            }
        }

        let textRect = NSRect(
            x: padX + iconSize + gap,
            y: (height - textSize.height) / 2 - 1,
            width: textSize.width,
            height: textSize.height
        )
        (label as NSString).draw(in: textRect, withAttributes: attrs)

        image.unlockFocus()
        return image
    }

    // MARK: - Calibrated Materials (No HDR Clipping)

    private static func satinMaterial(color: NSColor, shininess: CGFloat) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .blinn
        mat.diffuse.contents = color
        mat.specular.contents = NSColor(calibratedWhite: 0.35, alpha: 1)
        mat.shininess = shininess
        return mat
    }

    private static func darkGlassMaterial() -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .blinn
        mat.diffuse.contents = NSColor(calibratedRed: 0.07, green: 0.09, blue: 0.13, alpha: 1)
        mat.specular.contents = NSColor(calibratedWhite: 0.55, alpha: 1)
        mat.shininess = 0.85
        return mat
    }

    private static func highlightedGlassMaterial(accent: NSColor) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .blinn
        mat.diffuse.contents = accent
        mat.emission.contents = accent.withAlphaComponent(0.65)
        mat.specular.contents = NSColor.white
        mat.shininess = 0.8
        return mat
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject {
        weak var scnView: SCNView?
        var cameraPivot: SCNNode?
        var coachNodes: [Int: SCNNode] = [:]
        var markerNode: SCNNode?
        var barMarkerNode: SCNNode?
        var trolleyMarkerNode: SCNNode?
        var sleeperStrip: SCNNode?
        var catenaryStrip: SCNNode?
        var speedLinesStrip: SCNNode?

        var currentPortalKind: SNCFPortalKind?
        var currentCoachCount: Int = 0
        var currentIsDoubleConsist: Bool = false
        var currentReverseOrder: Bool = false
        private var currentSpeedKmh: Int = -1
        private var lastTrolleyLabel: String = ""
        private var yaw: CGFloat = 0.34
        private var pitch: CGFloat = -0.30

        func rebuildScene(
            in view: SCNView,
            portalKind: SNCFPortalKind,
            spec: RollingStockSpec,
            isDoubleConsist: Bool,
            reverseOrder: Bool,
            coachNumber: Int?,
            seatNumber: String?,
            barCoachNumber: Int?,
            trolleyCoachNumber: Int?,
            trolleyNextCoachNumber: Int?,
            speedKmh: Int
        ) {
            currentPortalKind = portalKind
            currentCoachCount = spec.coachCount
            currentIsDoubleConsist = isDoubleConsist
            currentReverseOrder = reverseOrder
            currentSpeedKmh = -1
            lastTrolleyLabel = ""

            view.scene = Train3DView.buildScene(
                spec: spec,
                isDoubleConsist: isDoubleConsist,
                reverseOrder: reverseOrder,
                coordinator: self
            )
            updateMarkers(
                coachNumber: coachNumber,
                seatNumber: seatNumber,
                barCoachNumber: barCoachNumber,
                trolleyCoachNumber: trolleyCoachNumber,
                trolleyNextCoachNumber: trolleyNextCoachNumber,
                spec: spec,
                isDoubleConsist: isDoubleConsist,
                animated: false
            )
            updateSpeed(speedKmh: speedKmh)
        }

        @objc func handlePan(_ recognizer: NSPanGestureRecognizer) {
            guard let pivot = cameraPivot else { return }
            let delta = recognizer.translation(in: scnView)
            recognizer.setTranslation(.zero, in: scnView)

            yaw = max(-1.15, min(1.15, yaw - delta.x * 0.012))
            pitch = max(-0.82, min(-0.10, pitch + delta.y * 0.010))
            pivot.eulerAngles = SCNVector3(pitch, yaw, 0)
        }

        func updateMarkers(
            coachNumber: Int?,
            seatNumber: String?,
            barCoachNumber: Int?,
            trolleyCoachNumber: Int?,
            trolleyNextCoachNumber: Int?,
            spec: RollingStockSpec,
            isDoubleConsist: Bool,
            animated: Bool = true
        ) {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.45 : 0.0
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

            let barColor = NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.04, alpha: 1)

            for (number, node) in coachNodes {
                let isSelected = (coachNumber != nil && number == coachNumber)
                let isBar = (!isSelected && barCoachNumber != nil && number == barCoachNumber)

                if let hull = node.childNode(withName: "hull_\(number)", recursively: false) {
                    let hullColor = isSelected
                        ? (spec.bodyColor.blended(withFraction: 0.35, of: .white) ?? spec.bodyColor)
                        : spec.bodyColor
                    hull.geometry?.firstMaterial = Train3DView.satinMaterial(color: hullColor, shininess: 0.4)
                }
                if let roof = node.childNode(withName: "roof_\(number)", recursively: false) {
                    let targetColor = isSelected ? spec.accentColor : (isBar ? barColor : spec.roofColor)
                    let roofMat = Train3DView.satinMaterial(color: targetColor, shininess: 0.3)
                    if isSelected {
                        roofMat.emission.contents = spec.accentColor.withAlphaComponent(0.35)
                    } else if isBar {
                        roofMat.emission.contents = barColor.withAlphaComponent(0.28)
                    }
                    roof.geometry?.firstMaterial = roofMat
                }
                for winName in ["win_upper_\(number)", "win_lower_\(number)"] {
                    if let win = node.childNode(withName: winName, recursively: false) {
                        if isSelected {
                            win.geometry?.firstMaterial = Train3DView.highlightedGlassMaterial(accent: spec.accentColor)
                        } else if isBar {
                            win.geometry?.firstMaterial = Train3DView.highlightedGlassMaterial(accent: barColor)
                        } else {
                            win.geometry?.firstMaterial = Train3DView.darkGlassMaterial()
                        }
                    }
                }
            }

            // Passenger seat beacon ("VOUS" / "YOU")
            var seatX: CGFloat?
            if let coachNumber, let target = coachNodes[coachNumber] {
                if let marker = markerNode {
                    marker.isHidden = false
                    let seatOffsetX: CGFloat = {
                        guard let raw = seatNumber,
                              let num = Int(raw.filter(\.isNumber)),
                              num > 0 else { return 0 }
                        let normalized = min(max(Double(num - 1) / 88.0, 0.0), 1.0)
                        return CGFloat((normalized - 0.5) * Double(spec.coachLength * 0.72))
                    }()
                    let seatOffsetZ: CGFloat = {
                        guard let raw = seatNumber,
                              let num = Int(raw.filter(\.isNumber)) else { return 0 }
                        return (num % 2 == 0) ? 0.09 : -0.09
                    }()
                    let xPos = target.position.x + seatOffsetX
                    seatX = xPos
                    marker.position = SCNVector3(xPos, spec.height + 0.24, seatOffsetZ)
                }
                cameraPivot?.position = SCNVector3(
                    isDoubleConsist ? target.position.x * 0.72 : target.position.x * 0.55,
                    0.28,
                    0
                )
            } else {
                markerNode?.isHidden = true
                cameraPivot?.position = SCNVector3(0, 0.28, 0)
            }

            // Bar car beacon ("BAR") — elevates smoothly if close to passenger badge
            var barX: CGFloat?
            if let barCoach = barCoachNumber, let target = coachNodes[barCoach], barCoach != coachNumber {
                let xPos = target.position.x
                barX = xPos
                let nearSeat = seatX.map { abs($0 - xPos) < 2.0 } ?? false
                let yPos = spec.height + (nearSeat ? 0.72 : 0.24)
                barMarkerNode?.isHidden = false
                barMarkerNode?.position = SCNVector3(xPos, yPos, 0)
            } else {
                barMarkerNode?.isHidden = true
            }

            // Live food trolley beacon ("CHARIOT →" / "← CHARIOT") — elevates automatically when passing near "VOUS" or "BAR"
            if let trolleyCoach = trolleyCoachNumber, let target = coachNodes[trolleyCoach] {
                let offsetX: CGFloat = (trolleyCoach == coachNumber) ? 0.36 : 0
                let xPos = target.position.x + offsetX
                let nearSeat = seatX.map { abs($0 - xPos) < 2.2 } ?? false
                let nearBar = barX.map { abs($0 - xPos) < 2.2 } ?? false
                let yPos = spec.height + ((nearSeat || nearBar) ? 0.74 : 0.24)
                trolleyMarkerNode?.isHidden = false
                trolleyMarkerNode?.position = SCNVector3(xPos, yPos, 0)

                let base = L10n.isFrench ? "CHARIOT" : "TROLLEY"
                let label: String = {
                    guard let next = trolleyNextCoachNumber, next > 0, next != trolleyCoach else { return base }
                    if let nextNode = coachNodes[next] {
                        return nextNode.position.x > target.position.x ? "\(base) →" : "← \(base)"
                    }
                    let movingRight = currentReverseOrder ? (next > trolleyCoach) : (next < trolleyCoach)
                    return movingRight ? "\(base) →" : "← \(base)"
                }()
                if label != lastTrolleyLabel,
                   let planeNode = trolleyMarkerNode?.childNode(withName: "badgePlane", recursively: true),
                   let plane = planeNode.geometry as? SCNPlane {
                    lastTrolleyLabel = label
                    let emerald = NSColor(calibratedRed: 0.16, green: 0.78, blue: 0.45, alpha: 1)
                    let img = Train3DView.renderBadgeImage(symbolName: "cart.fill", label: label, color: emerald)
                    let aspect = img.size.width / max(img.size.height, 1)
                    plane.width = 0.42 * aspect
                    plane.firstMaterial?.diffuse.contents = img
                }
            } else {
                trolleyMarkerNode?.isHidden = true
            }

            SCNTransaction.commit()
        }

        func updateSpeed(speedKmh: Int) {
            guard speedKmh != currentSpeedKmh else { return }
            currentSpeedKmh = speedKmh

            sleeperStrip?.removeAction(forKey: "railMotion")
            catenaryStrip?.removeAction(forKey: "mastMotion")
            speedLinesStrip?.removeAction(forKey: "streakMotion")

            guard speedKmh > 2 else {
                speedLinesStrip?.isHidden = true
                return
            }

            // True 1:10 scale speed: speedKmh / 3.6 m/s -> / 10 SceneKit units/s
            let unitsPerSecond = max(0.3, Double(speedKmh) / 36.0)

            if let sleepers = sleeperStrip {
                let d = 0.42 / unitsPerSecond
                let shift = SCNAction.moveBy(x: -0.42, y: 0, z: 0, duration: d)
                let reset = SCNAction.moveBy(x: 0.42, y: 0, z: 0, duration: 0)
                sleepers.runAction(.repeatForever(.sequence([shift, reset])), forKey: "railMotion")
            }

            if let masts = catenaryStrip {
                let d = 4.2 / unitsPerSecond
                let shift = SCNAction.moveBy(x: -4.2, y: 0, z: 0, duration: d)
                let reset = SCNAction.moveBy(x: 4.2, y: 0, z: 0, duration: 0)
                masts.runAction(.repeatForever(.sequence([shift, reset])), forKey: "mastMotion")
            }

            if let streaks = speedLinesStrip {
                streaks.isHidden = speedKmh < 40
                let d = 5.0 / (unitsPerSecond * 1.45)
                let shift = SCNAction.moveBy(x: -5.0, y: 0, z: 0, duration: d)
                let reset = SCNAction.moveBy(x: 5.0, y: 0, z: 0, duration: 0)
                streaks.runAction(.repeatForever(.sequence([shift, reset])), forKey: "streakMotion")
            }
        }
    }
}
