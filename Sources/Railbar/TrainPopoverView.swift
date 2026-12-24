import SwiftUI

private enum JourneyScope: String, CaseIterable, Identifiable {
    case personal = "Mon trajet"
    case global = "Trajet global"

    var id: String { rawValue }
}

private enum Theme {
    static let bg = Color(red: 9 / 255, green: 12 / 255, blue: 18 / 255)
    static let surface = Color.white.opacity(0.045)
    static let border = Color.white.opacity(0.09)
    static let fg = Color(red: 232 / 255, green: 237 / 255, blue: 245 / 255)
    static let dim = Color(red: 138 / 255, green: 148 / 255, blue: 166 / 255)
    static let highspeed = Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255)    // #3b82f6
    static let longDistance = Color(red: 249 / 255, green: 115 / 255, blue: 22 / 255) // #f97316
    static let okGreen = Color(red: 34 / 255, green: 197 / 255, blue: 94 / 255)      // #22c55e
    static let warnYellow = Color(red: 250 / 255, green: 204 / 255, blue: 21 / 255)  // #facc15

    // easeOutCubic (0.215, 0.61, 0.355, 1.0) — matches _StaggeredEntrance
    static let easeOutCubic = Animation.timingCurve(0.215, 0.61, 0.355, 1.0, duration: 0.28)
    static let snappy = Animation.spring(response: 0.26, dampingFraction: 0.84)
    static let staggerStep: Double = 0.014 // 14 ms per item

    static let ouigoPink = Color(red: 229 / 255, green: 0 / 255, blue: 125 / 255)    // #e5007d

    static func accent(for kind: SNCFPortalKind) -> Color {
        switch kind {
        case .tgv: return highspeed
        case .ouigo: return ouigoPink
        case .intercites: return longDistance
        }
    }
}

// MARK: - Staggered Entrance (14 ms/card + easeOutCubic slide-up + opacity)

private struct StaggeredEntrance: ViewModifier {
    let visible: Bool
    let index: Int

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 10)
            .animation(
                visible ? Theme.easeOutCubic.delay(Double(index) * Theme.staggerStep) : .easeOut(duration: 0.1),
                value: visible
            )
    }
}

private extension View {
    func staggeredEntrance(_ visible: Bool, index: Int) -> some View {
        modifier(StaggeredEntrance(visible: visible, index: index))
    }
}

// MARK: - Tactile Ripple Button (Origin Ripple + 0.94 Press Bounce)

private struct TactileRippleButton<Label: View>: View {
    let cornerRadius: CGFloat
    let rippleColor: Color
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var isPressed: Bool = false
    @State private var rippleOrigin: CGPoint = .zero
    @State private var rippleProgress: CGFloat = 0
    @State private var rippleOpacity: Double = 0
    @State private var rippleID: Int = 0

    init(
        cornerRadius: CGFloat = 7,
        rippleColor: Color = .white,
        action: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.cornerRadius = cornerRadius
        self.rippleColor = rippleColor
        self.action = action
        self.label = label
    }

    var body: some View {
        label()
            .overlay {
                GeometryReader { geo in
                    let maxRadius = hypot(geo.size.width, geo.size.height) * 1.15
                    Circle()
                        .fill(rippleColor.opacity(rippleOpacity))
                        .frame(width: maxRadius * 2 * rippleProgress, height: maxRadius * 2 * rippleProgress)
                        .position(rippleOrigin)
                        .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .scaleEffect(isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isPressed)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isPressed {
                            isPressed = true
                            triggerRipple(at: value.location)
                        }
                    }
                    .onEnded { _ in
                        isPressed = false
                        action()
                    }
            )
    }

    private func triggerRipple(at point: CGPoint) {
        rippleID += 1
        let current = rippleID
        rippleOrigin = point
        rippleProgress = 0.05
        rippleOpacity = 0.28

        withAnimation(.timingCurve(0.215, 0.61, 0.355, 1.0, duration: 0.38)) {
            rippleProgress = 1.0
            rippleOpacity = 0.0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if rippleID == current {
                rippleProgress = 0
            }
        }
    }
}

// MARK: - Root Popover View

struct TrainPopoverView: View {
    @Bindable var tracker: TrainTracker

    private var appeared: Bool { tracker.isPopoverPresented }

    private var stateKey: String {
        switch tracker.state {
        case .searching: return "searching"
        case .offline(let r): return "offline-\(r)"
        case .connected(let s): return "connected-\(s.trainLabel)"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch tracker.state {
                case .connected(let snapshot):
                    ConnectedContent(
                        snapshot: snapshot,
                        tracker: tracker,
                        appeared: appeared
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
                case .searching:
                    EmptyStateView(
                        icon: "wifi",
                        title: "RECHERCHE DU PORTAIL",
                        subtitle: "Connexion au portail embarqué SNCF en cours…"
                    )
                    .staggeredEntrance(appeared, index: 0)
                    .transition(.opacity)
                case .offline(let reason):
                    OfflineStateView(reason: reason, tracker: tracker)
                        .staggeredEntrance(appeared, index: 0)
                        .transition(.opacity)
                }
            }
            .animation(Theme.easeOutCubic, value: stateKey)

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)

            FooterBar(tracker: tracker)
                .staggeredEntrance(appeared, index: 8)
        }
        .frame(width: 336)
        .background(Theme.bg.opacity(0.965))
        .foregroundStyle(Theme.fg)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Connected View

private struct ConnectedContent: View {
    let snapshot: TrainSnapshot
    @Bindable var tracker: TrainTracker
    let appeared: Bool

    @State private var scope: JourneyScope = .personal
    @State private var showDossierFallback: Bool = false
    @State private var dossierReference: String = ""
    @State private var dossierLastName: String = ""
    @Namespace private var scopeNamespace

    private var accent: Color { Theme.accent(for: snapshot.portalKind) }

    private var personalDestIndex: Int? {
        snapshot.stopIndex(matching: tracker.personalDestinationCode)
    }

    private var personalMetrics: JourneyMetrics? {
        snapshot.personalMetrics(
            originCode: tracker.personalOriginCode,
            destinationCode: tracker.personalDestinationCode
        )
    }

    private var hasDistinctPersonalLeg: Bool {
        guard let destIdx = personalDestIndex else { return false }
        return destIdx > 0 && destIdx < snapshot.stops.count - 1
    }

    private var activeMetrics: JourneyMetrics {
        if scope == .personal, let personal = personalMetrics {
            return personal
        }
        return snapshot.globalMetrics
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            headerSection
                .staggeredEntrance(appeared, index: 0)

            train3DSection
                .staggeredEntrance(appeared, index: 1)

            if showDossierFallback && !tracker.hasCalendarOrDossierTicket {
                dossierFallbackSection
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing)),
                        removal: .opacity.combined(with: .scale(scale: 0.95, anchor: .topTrailing))
                    ))
            }

            progressAndOdometerSection
                .staggeredEntrance(appeared, index: 2)

            if !snapshot.stops.isEmpty {
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
                    .staggeredEntrance(appeared, index: 3)

                stopsSection
            }
        }
        .padding(16)
        .animation(Theme.snappy, value: hasDistinctPersonalLeg)
        .animation(Theme.snappy, value: showDossierFallback)
        .onChange(of: showDossierFallback) { _, _ in
            tracker.layoutPulse += 1
        }
    }

    // MARK: - Telemetry Header

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(accent)
                        .frame(width: 7, height: 7)
                        .shadow(color: accent, radius: 5)

                    Text(snapshot.trainLabel.uppercased())
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.fg)
                }

                statusBadge
            }

            Spacer()

            if snapshot.isLiveTelemetry {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(snapshot.speedKmh)")
                        .font(.system(size: 34, weight: .semibold, design: .monospaced))
                        .tracking(-1.0)
                        .monospacedDigit()
                        .foregroundStyle(Theme.fg)
                        .contentTransition(.numericText())
                        .animation(Theme.snappy, value: snapshot.speedKmh)

                    Text("KM/H")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(Theme.dim)
                }
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Formatters.clock(snapshot.destination?.effectiveDate))
                        .font(.system(size: 26, weight: .semibold, design: .monospaced))
                        .tracking(-0.8)
                        .monospacedDigit()
                        .foregroundStyle(Theme.fg)
                        .contentTransition(.numericText())

                    Text("HORS WI-FI")
                        .font(.system(size: 8.5, weight: .semibold))
                        .tracking(0.7)
                        .foregroundStyle(Theme.dim)
                }
            }
        }
    }

    private var statusBadge: some View {
        let delay = activeMetrics.delayMinutes
        let dotColor = delay > 0 ? Theme.warnYellow : Theme.okGreen

        return HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 5.5, height: 5.5)
                .shadow(color: dotColor.opacity(0.8), radius: 3)

            if delay > 0 {
                Text("RETARD +\(delay) MIN")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(Theme.warnYellow)
            } else {
                Text("À L'HEURE")
                    .font(.system(size: 9.5, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(Theme.dim)
            }
        }
        .animation(Theme.snappy, value: delay)
    }

    // MARK: - 3D Consist Panel

    private var train3DSection: some View {
        VStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.surface)

                Train3DView(
                    portalKind: snapshot.portalKind,
                    speedKmh: snapshot.speedKmh,
                    coachNumber: tracker.effectiveCoachNumber,
                    seatNumber: tracker.effectiveSeatNumber
                )
            }
            .frame(height: 118)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )

            HStack(spacing: 6) {
                Text(seatSummaryLabel)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(hasSeatInfo ? Theme.fg : Theme.dim)
                    .lineLimit(1)
                    .animation(Theme.snappy, value: seatSummaryLabel)

                Spacer()

                if tracker.calendarSeat == nil {
                    if tracker.calendarAccess == .denied {
                        TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 9.5, weight: .medium))
                                Text("RÉGLAGES")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .tracking(0.5)
                            }
                            .foregroundStyle(Theme.dim)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                        }
                        .help("Ouvrir Réglages Système → Calendriers")
                    } else if tracker.calendarAccess == .unknown {
                        TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                            Task { await tracker.syncCalendarSeat() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 9.5, weight: .medium))
                                Text("CALENDRIER")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .tracking(0.5)
                            }
                            .foregroundStyle(Theme.dim)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                        }
                        .help("Synchroniser la place et la descente depuis Calendrier Apple")
                    }

                    // Dossier fallback only shown when Calendar did not provide a ticket and onboard Wi-Fi is active
                    if snapshot.isLiveTelemetry && tracker.dossierTicket == nil {
                        TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                            withAnimation(Theme.snappy) {
                                showDossierFallback.toggle()
                            }
                        } label: {
                            Text("DOSSIER")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .tracking(0.5)
                                .foregroundStyle(showDossierFallback ? .white : Theme.dim)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(showDossierFallback ? accent : Color.white.opacity(0.06))
                                )
                        }
                        .help("Renseigner votre code dossier et nom sans utiliser Calendrier")
                    }
                }
            }
        }
    }

    private var hasSeatInfo: Bool {
        tracker.effectiveCoachNumber != nil
            || tracker.effectiveSeatNumber != nil
            || tracker.dossierTicket != nil
    }

    private var seatSummaryLabel: String {
        var parts: [String] = []
        if let coach = tracker.effectiveCoachNumber {
            parts.append("Voiture \(coach)")
        }
        if let seat = tracker.effectiveSeatNumber {
            parts.append("Place \(seat)")
        }
        if let cls = tracker.effectiveTravelClass, tracker.hasCalendarOrDossierTicket {
            parts.append(cls == "1" ? "1re cl." : "\(cls)e cl.")
        }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        if let dossier = tracker.dossierTicket {
            return "Dossier \(dossier.reference)"
        }
        switch tracker.calendarAccess {
        case .denied:
            return "Accès Calendrier refusé"
        case .unknown:
            return "Calendrier non autorisé"
        case .authorized:
            return "Absent du Calendrier"
        }
    }

    private var dossierFallbackSection: some View {
        let canSubmit = !tracker.isLoadingDossier
            && dossierReference.trimmingCharacters(in: .whitespaces).count == 6
            && !dossierLastName.trimmingCharacters(in: .whitespaces).isEmpty

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                TextField("Code dossier", text: $dossierReference)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(width: 98)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )

                TextField("Nom", text: $dossierLastName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )

                TactileRippleButton(cornerRadius: 7, rippleColor: .white) {
                    guard canSubmit else { return }
                    Task {
                        if await tracker.lookupDossier(
                            reference: dossierReference,
                            lastName: dossierLastName
                        ) != nil {
                            withAnimation(Theme.snappy) {
                                showDossierFallback = false
                            }
                        }
                    }
                } label: {
                    Group {
                        if tracker.isLoadingDossier {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Text("OK")
                                .font(.system(size: 11, weight: .semibold))
                        }
                    }
                    .frame(width: 38, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(canSubmit ? accent : Color.white.opacity(0.08))
                    )
                    .foregroundStyle(canSubmit ? .white : Theme.dim)
                }
            }

            if let error = tracker.dossierError {
                Text(error)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.warnYellow)
                    .transition(.opacity)
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    // MARK: - Progress Gauge & Odometers

    private var progressAndOdometerSection: some View {
        let metrics = activeMetrics
        return VStack(alignment: .leading, spacing: 10) {
            if hasDistinctPersonalLeg {
                HStack(spacing: 4) {
                    ForEach(JourneyScope.allCases) { item in
                        let selected = (scope == item)
                        TactileRippleButton(cornerRadius: 7, rippleColor: .white) {
                            withAnimation(Theme.snappy) {
                                scope = item
                            }
                        } label: {
                            Text(item.rawValue.uppercased())
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(accent)
                                            .matchedGeometryEffect(id: "scopePill", in: scopeNamespace)
                                    } else {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Color.white.opacity(0.05))
                                    }
                                }
                                .foregroundStyle(selected ? .white : Theme.dim)
                        }
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }

            VStack(spacing: 6) {
                HStack {
                    Text(metrics.originLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                    Spacer()
                    Text(metrics.destinationLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.fg)
                        .lineLimit(1)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.09))
                        Capsule()
                            .fill(accent)
                            .frame(width: max(5, geo.size.width * metrics.progressFraction))
                            .shadow(color: accent.opacity(0.6), radius: 4)
                            .animation(Theme.easeOutCubic, value: metrics.progressFraction)
                    }
                }
                .frame(height: 3.5)
            }

            HStack(spacing: 0) {
                odometerCell(
                    value: metrics.remainingTime.map { Formatters.compactDuration($0) } ?? "—",
                    label: "RESTANT"
                )
                Spacer()
                odometerCell(
                    value: metrics.remainingDistanceKm.map { "\($0) km" } ?? "—",
                    label: "DISTANCE"
                )
                Spacer()
                odometerCell(
                    value: "\(metrics.progressPercent) %",
                    label: "PROGRESSION",
                    alignment: .trailing
                )
            }
            .padding(.top, 2)
        }
    }

    private func odometerCell(
        value: String,
        label: String,
        alignment: HorizontalAlignment = .leading
    ) -> some View {
        VStack(alignment: alignment, spacing: 2.5) {
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Theme.fg)
                .contentTransition(.numericText())
                .animation(Theme.snappy, value: value)
            Text(label)
                .font(.system(size: 8.5, weight: .medium))
                .tracking(0.7)
                .foregroundStyle(Theme.dim)
        }
    }

    // MARK: - Stops Timeline (each stop staggers by 14 ms)

    private var stopsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(snapshot.stops.enumerated()), id: \.element.id) { index, stop in
                let isNext = snapshot.nextStopIndex == index
                let isPassed = snapshot.nextStopIndex.map { index < $0 } ?? false
                let isLast = index == snapshot.stops.count - 1
                let isPersonalDest = personalDestIndex == index
                let isAfterPersonalDest = personalDestIndex.map { index > $0 } ?? false

                TactileRippleButton(cornerRadius: 6, rippleColor: accent) {
                    if index > 0 {
                        withAnimation(Theme.snappy) {
                            if isPersonalDest {
                                tracker.personalDestinationCode = nil
                            } else {
                                tracker.personalDestinationCode = stop.code
                                scope = .personal
                            }
                            tracker.layoutPulse += 1
                        }
                    }
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        timelineNode(
                            isPassed: isPassed,
                            isNext: isNext,
                            isPersonalDest: isPersonalDest,
                            isAfterPersonalDest: isAfterPersonalDest,
                            isFirst: index == 0,
                            isLast: isLast
                        )

                        Text(stop.label)
                            .font(.system(size: 11.5, weight: (isNext || isPersonalDest) ? .semibold : .regular))
                            .foregroundStyle(
                                (isPassed || isAfterPersonalDest)
                                    ? Theme.dim.opacity(0.45)
                                    : (isPersonalDest ? accent : (isNext ? Theme.fg : Theme.dim))
                            )
                            .lineLimit(1)

                        if isPersonalDest && !isLast {
                            Text("DESCENTE")
                                .font(.system(size: 8, weight: .bold))
                                .tracking(0.5)
                                .foregroundStyle(accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(accent.opacity(0.16), in: Capsule())
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }

                        Spacer()

                        if stop.delayMinutes > 0 && !isPassed {
                            Text("+\(stop.delayMinutes)'")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Theme.warnYellow)
                        }

                        Text(Formatters.clock(stop.effectiveDate))
                            .font(.system(size: 11.5, weight: (isNext || isPersonalDest) ? .semibold : .regular, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(
                                (isPassed || isAfterPersonalDest)
                                    ? Theme.dim.opacity(0.45)
                                    : (isNext ? Theme.fg : Theme.dim)
                            )
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 25)
                }
                .staggeredEntrance(appeared, index: 5 + index)
                .help(index > 0 ? "Définir comme gare de descente" : "")
            }
        }
    }

    private func timelineNode(
        isPassed: Bool,
        isNext: Bool,
        isPersonalDest: Bool,
        isAfterPersonalDest: Bool,
        isFirst: Bool,
        isLast: Bool
    ) -> some View {
        let active = isNext || isPersonalDest
        return VStack(spacing: 0) {
            Rectangle()
                .fill(isFirst ? .clear : Color.white.opacity((isPassed || isAfterPersonalDest) ? 0.08 : 0.18))
                .frame(width: 1.5, height: 8)

            Circle()
                .fill(active ? accent : Color.white.opacity((isPassed || isAfterPersonalDest) ? 0.16 : 0.35))
                .frame(width: active ? 7 : 5, height: active ? 7 : 5)
                .shadow(color: active ? accent.opacity(0.85) : .clear, radius: 4)

            Rectangle()
                .fill(isLast ? .clear : Color.white.opacity((isPassed || isAfterPersonalDest || isPersonalDest) ? 0.08 : 0.18))
                .frame(width: 1.5, height: 8)
        }
        .frame(width: 10)
    }
}

// MARK: - Empty / Offline State

private struct OfflineStateView: View {
    let reason: OfflineReason
    @Bindable var tracker: TrainTracker

    private var icon: String {
        switch reason {
        case .noWifiAndCalendarDenied, .noWifiAndCalendarNotAuthorized:
            return "calendar.badge.exclamationmark"
        case .noWifiAndNoCalendarEvent:
            return "wifi.slash"
        }
    }

    private var title: String {
        switch reason {
        case .noWifiAndCalendarDenied:
            return "ACCÈS CALENDRIER REFUSÉ"
        case .noWifiAndCalendarNotAuthorized:
            return "HORS WI-FI SNCF"
        case .noWifiAndNoCalendarEvent:
            return "AUCUN TRAIN EN COURS"
        }
    }

    private var subtitle: String {
        switch reason {
        case .noWifiAndCalendarDenied:
            return "Non connecté au Wi-Fi SNCF et accès à Calendrier Apple refusé."
        case .noWifiAndCalendarNotAuthorized:
            return "Non connecté au Wi-Fi SNCF. Autorisez Calendrier Apple pour suivre vos trajets hors Wi-Fi."
        case .noWifiAndNoCalendarEvent:
            return "Non connecté au Wi-Fi SNCF et aucun trajet détecté dans Calendrier Apple."
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(Theme.dim)

            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(1.0)
                .foregroundStyle(Theme.fg)

            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if reason == .noWifiAndCalendarNotAuthorized {
                TactileRippleButton(cornerRadius: 7, rippleColor: .white) {
                    Task { await tracker.requestCalendarAccessAndRefresh() }
                } label: {
                    Text("AUTORISER CALENDRIER")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Theme.highspeed)
                        )
                }
                .padding(.top, 2)
            } else if reason == .noWifiAndCalendarDenied {
                TactileRippleButton(cornerRadius: 7, rippleColor: .white) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Text("OUVRIR RÉGLAGES")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Theme.highspeed)
                        )
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 24)
    }
}

private struct EmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(Theme.dim)
                .padding(.bottom, 2)

            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(1.0)
                .foregroundStyle(Theme.fg)

            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 26)
    }
}

// MARK: - Footer Controls

private struct FooterBar: View {
    @Bindable var tracker: TrainTracker

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(MenuBarDisplayStyle.allCases) { style in
                    Button {
                        tracker.displayStyle = style
                    } label: {
                        if tracker.displayStyle == style {
                            Label(style.rawValue, systemImage: "checkmark")
                        } else {
                            Text(style.rawValue)
                        }
                    }
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.dim)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Affichage dans la barre des menus")

            Spacer()

            TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                Task { await tracker.refreshNow() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 24, height: 22)
            }
            .help("Actualiser maintenant")

            TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 24, height: 22)
            }
            .help("Quitter Railbar")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
    }
}
