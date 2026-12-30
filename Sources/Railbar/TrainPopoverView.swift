import SwiftUI

private enum VisualMode: String, CaseIterable, Identifiable {
    case model3D
    case map

    var id: String { rawValue }

    var title: String {
        switch self {
        case .model3D: return L10n.view3D
        case .map: return L10n.viewMap
        }
    }
}

private enum DetailTab: String, CaseIterable, Identifiable {
    case stops
    case menu
    case stats

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stops: return L10n.tabStops
        case .menu: return L10n.tabMenu
        case .stats: return L10n.tabStats
        }
    }
}

private enum JourneyScope: String, CaseIterable, Identifiable {
    case personal
    case global

    var id: String { rawValue }

    var title: String {
        switch self {
        case .personal: return L10n.scopePersonal
        case .global: return L10n.scopeGlobal
        }
    }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: (visible || reduceMotion) ? 0 : 10)
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.12)
                    : (visible ? Theme.easeOutCubic.delay(Double(index) * Theme.staggerStep) : .easeOut(duration: 0.1)),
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
    @State private var rippleResetTask: Task<Void, Never>?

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
            .onDisappear {
                rippleResetTask?.cancel()
            }
    }

    private func triggerRipple(at point: CGPoint) {
        rippleResetTask?.cancel()
        rippleOrigin = point
        rippleProgress = 0.05
        rippleOpacity = 0.28

        withAnimation(.timingCurve(0.215, 0.61, 0.355, 1.0, duration: 0.38)) {
            rippleProgress = 1.0
            rippleOpacity = 0.0
        }

        rippleResetTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            rippleProgress = 0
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
                        title: L10n.searchingTitle,
                        subtitle: L10n.searchingSubtitle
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

            if let update = tracker.availableUpdate {
                UpdateBanner(update: update)
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
            }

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
    @State private var visualMode: VisualMode = .model3D
    @State private var detailTab: DetailTab = .stops
    @State private var showDossierFallback: Bool = false
    @State private var dossierReference: String = ""
    @State private var dossierLastName: String = ""
    @Namespace private var scopeNamespace
    @Namespace private var tabNamespace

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

            if let coverage = tracker.coverage, snapshot.isLiveTelemetry {
                coverageRadarSection(coverage)
                    .staggeredEntrance(appeared, index: 2)
            }

            if let refundPercent = G30Claim.compensationPercent(for: activeMetrics.delayMinutes) {
                g30BannerSection(delay: activeMetrics.delayMinutes, percent: refundPercent)
                    .staggeredEntrance(appeared, index: 2)
            }

            if showDossierFallback && !tracker.hasCalendarOrDossierTicket {
                dossierFallbackSection
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing)),
                        removal: .opacity.combined(with: .scale(scale: 0.95, anchor: .topTrailing))
                    ))
            }

            progressAndOdometerSection
                .staggeredEntrance(appeared, index: 3)

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
                .staggeredEntrance(appeared, index: 4)

            detailTabsSection
                .staggeredEntrance(appeared, index: 4)

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    switch detailTab {
                    case .stops:
                        VStack(alignment: .leading, spacing: 10) {
                            if !snapshot.stops.isEmpty {
                                stopsSection
                            }
                            if !tracker.destinationConnections.isEmpty {
                                Rectangle()
                                    .fill(Theme.border)
                                    .frame(height: 1)
                                connectionsSection
                            }
                        }
                    case .menu:
                        menuSection
                    case .stats:
                        statsSection
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .id(detailTab)
                .transition(.opacity)
            }
            .frame(height: 184, alignment: .top)
            .mask(
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(
                        colors: [.black, .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 14)
                }
            )
            .animation(.easeOut(duration: 0.16), value: detailTab)
        }
        .padding(16)
        .animation(Theme.snappy, value: hasDistinctPersonalLeg)
        .animation(Theme.snappy, value: showDossierFallback)
        .animation(Theme.snappy, value: visualMode)
        .onChange(of: showDossierFallback) { _, _ in
            tracker.layoutPulse += 1
        }
        .onChange(of: hasDistinctPersonalLeg) { _, _ in
            tracker.layoutPulse += 1
        }
        .onChange(of: G30Claim.isEligible(delayMinutes: activeMetrics.delayMinutes)) { _, _ in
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

                    Text(L10n.offWifi)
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
                Text(L10n.delayMinutes(delay))
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(Theme.warnYellow)
            } else {
                Text(L10n.onTime)
                    .font(.system(size: 9.5, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(Theme.dim)
            }
        }
        .animation(Theme.snappy, value: delay)
    }

    // MARK: - 3D Consist / Live Rail Map Panel

    private var train3DSection: some View {
        VStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.surface)

                if visualMode == .model3D {
                    let barCoach: Int? = {
                        if let reported = tracker.onboardServices.bar?.coachNumber { return reported }
                        if tracker.onboardServices.bar != nil && snapshot.portalKind == .tgv {
                            return ((tracker.effectiveCoachNumber ?? 0) >= 11) ? 14 : 4
                        }
                        return nil
                    }()
                    Train3DView(
                        portalKind: snapshot.portalKind,
                        trainLabel: snapshot.trainLabel,
                        speedKmh: snapshot.speedKmh,
                        coachNumber: tracker.effectiveCoachNumber,
                        seatNumber: tracker.effectiveSeatNumber,
                        barCoachNumber: barCoach,
                        trolleyCoachNumber: tracker.onboardServices.trolley?.coachNumber,
                        trolleyNextCoachNumber: tracker.onboardServices.trolley?.nextCoachNumber,
                        minObservedCoaches: tracker.maxObservedCoach,
                        reverseOrder: tracker.reverseConsistOrder
                    )
                    .transition(.opacity)
                } else {
                    TrainMapView(
                        snapshot: snapshot,
                        routePoints: tracker.routePoints,
                        personalDestinationCode: tracker.personalDestinationCode,
                        accent: accent
                    )
                    .transition(.opacity)
                }
            }
            .frame(height: 118)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )

            HStack(spacing: 6) {
                if !hasSeatInfo && (tracker.calendarAccess == .denied || tracker.calendarAccess == .unknown) {
                    let isDenied = tracker.calendarAccess == .denied
                    TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                        if isDenied {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                                NSWorkspace.shared.open(url)
                                tracker.onDismissPanel?()
                            }
                        } else {
                            Task { await tracker.syncCalendarSeat() }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isDenied ? "calendar.badge.exclamationmark" : "calendar.badge.plus")
                                .font(.system(size: 10, weight: .medium))
                            Text(L10n.calendarButton)
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .tracking(0.5)
                        }
                        .foregroundStyle(isDenied ? Theme.warnYellow : Theme.dim)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isDenied ? Theme.warnYellow.opacity(0.12) : Color.white.opacity(0.06))
                        )
                    }
                    .fixedSize()
                    .help(isDenied ? L10n.helpOpenCalendarSettings : L10n.helpSyncCalendar)
                } else {
                    Text(seatSummaryLabel)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(hasSeatInfo ? Theme.fg : Theme.dim)
                        .lineLimit(1)
                        .animation(Theme.snappy, value: seatSummaryLabel)
                }

                if let cls = tracker.effectiveTravelClass, tracker.hasCalendarOrDossierTicket {
                    let isFirst = cls.hasPrefix("1")
                    Text(L10n.travelClass(cls).uppercased())
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(0.4)
                        .foregroundStyle(isFirst ? Theme.warnYellow : Theme.dim)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isFirst ? Theme.warnYellow.opacity(0.14) : Color.white.opacity(0.07))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isFirst ? Theme.warnYellow.opacity(0.32) : Theme.border, lineWidth: 0.75)
                        )
                        .fixedSize()
                }

                Spacer()

                if visualMode == .model3D {
                    TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                        withAnimation(Theme.snappy) {
                            tracker.reverseConsistOrder.toggle()
                        }
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(tracker.reverseConsistOrder ? accent : Theme.dim)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Theme.border, lineWidth: 1)
                            )
                    }
                    .fixedSize()
                    .help(L10n.helpFlipConsist)
                }

                HStack(spacing: 2) {
                    ForEach(VisualMode.allCases) { mode in
                        let selected = (visualMode == mode)
                        TactileRippleButton(cornerRadius: 5, rippleColor: .white) {
                            withAnimation(Theme.snappy) {
                                visualMode = mode
                            }
                        } label: {
                            Text(mode.title)
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .tracking(0.5)
                                .foregroundStyle(selected ? .white : Theme.dim)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(selected ? accent.opacity(0.9) : Color.clear)
                                )
                        }
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: 1)
                )

                if tracker.calendarSeat == nil {
                    // Dossier fallback only shown when Calendar did not provide a ticket and onboard Wi-Fi is active
                    if snapshot.isLiveTelemetry && tracker.dossierTicket == nil {
                        TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                            withAnimation(Theme.snappy) {
                                showDossierFallback.toggle()
                            }
                        } label: {
                            Text(L10n.dossierButton)
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .tracking(0.5)
                                .foregroundStyle(showDossierFallback ? .white : Theme.dim)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(showDossierFallback ? accent : Color.white.opacity(0.06))
                                )
                        }
                        .fixedSize()
                        .help(L10n.helpDossierFallback)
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
            parts.append(L10n.coach(coach))
        }
        if let seat = tracker.effectiveSeatNumber {
            parts.append(L10n.seat(seat))
        }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        if let dossier = tracker.dossierTicket {
            return L10n.bookingRef(dossier.reference)
        }
        switch tracker.calendarAccess {
        case .denied:
            return L10n.calendarDeniedShort
        case .unknown:
            return L10n.calendarNotAuthShort
        case .authorized:
            return L10n.notInCalendar
        }
    }

    private var dossierFallbackSection: some View {
        let canSubmit = !tracker.isLoadingDossier
            && dossierReference.trimmingCharacters(in: .whitespaces).count == 6
            && !dossierLastName.trimmingCharacters(in: .whitespaces).isEmpty

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                TextField(L10n.dossierPlaceholder, text: $dossierReference)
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

                TextField(L10n.lastNamePlaceholder, text: $dossierLastName)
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
                            Text(item.title.uppercased())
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
                HStack(spacing: 6) {
                    Text(metrics.originLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                    Spacer()
                    Text(metrics.destinationLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.fg)
                        .lineLimit(1)
                    if let weather = tracker.onboardServices.weather {
                        HStack(spacing: 3) {
                            Image(systemName: weather.symbolName)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.dim)
                            Text("\(weather.temperatureC)°")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Theme.dim)
                        }
                    }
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
                    label: L10n.remaining
                )
                Spacer()
                odometerCell(
                    value: metrics.remainingDistanceKm.map { "\($0) km" } ?? "—",
                    label: L10n.distance
                )
                Spacer()
                odometerCell(
                    value: "\(metrics.progressPercent) %",
                    label: L10n.progress,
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

    // MARK: - Wi-Fi Coverage Radar

    private func coverageRadarSection(_ coverage: CoverageSummary) -> some View {
        let isWarning = coverage.nextWeakZoneMinutes != nil
        let statusText: String = {
            guard let mins = coverage.nextWeakZoneMinutes else { return L10n.wifiStable }
            return mins == 0 ? L10n.weakZoneNow : L10n.weakZoneIn(mins)
        }()

        return HStack(spacing: 8) {
            Image(systemName: isWarning ? "wifi.exclamationmark" : "wifi")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isWarning ? Theme.warnYellow : Theme.okGreen)

            Text(statusText)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isWarning ? Theme.warnYellow : Theme.dim)
                .lineLimit(1)

            Spacer()

            HStack(spacing: 2) {
                ForEach(Array(coverage.upcomingLevels.enumerated()), id: \.offset) { _, level in
                    let barColor: Color = switch level {
                    case 0...1: Theme.warnYellow
                    case 2...3: accent
                    default: Theme.okGreen
                    }
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(barColor.opacity(level == 0 ? 0.35 : 0.85))
                        .frame(width: 3, height: CGFloat(max(3, level * 2 + 2)))
                }
            }
            .frame(height: 12, alignment: .bottom)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isWarning ? Theme.warnYellow.opacity(0.28) : Theme.border, lineWidth: 1)
        )
    }

    // MARK: - SNCF Delay Compensation Banner (G30)

    private func g30BannerSection(delay: Int, percent: Int) -> some View {
        let metrics = activeMetrics
        return HStack(spacing: 8) {
            Image(systemName: "eurosign.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.warnYellow)

            Text(L10n.g30BannerTitle(percent: percent))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.warnYellow)
                .lineLimit(1)

            Spacer()

            TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                let summary = G30Claim.summaryText(
                    trainLabel: snapshot.trainLabel,
                    origin: metrics.originLabel,
                    destination: metrics.destinationLabel,
                    date: snapshot.updatedAt,
                    delayMinutes: delay,
                    bookingReference: tracker.dossierTicket?.reference
                )
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(summary, forType: .string)
                NSWorkspace.shared.open(G30Claim.claimURL)
                tracker.onDismissPanel?()
            } label: {
                Text(L10n.g30ClaimButton)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Theme.warnYellow)
                    )
            }
            .fixedSize()
            .help(L10n.helpG30Claim)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.warnYellow.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.warnYellow.opacity(0.32), lineWidth: 1)
        )
    }

    // MARK: - Detail Tabs (Stops / Connections / Stats)

    private var hasOnboardFood: Bool {
        let s = tracker.onboardServices
        return s.bar != nil || s.trolley != nil || !s.barMenu.isEmpty
    }

    private var visibleDetailTabs: [DetailTab] {
        if hasOnboardFood {
            return [.stops, .menu, .stats]
        }
        return [.stops, .stats]
    }

    private var detailTabsSection: some View {
        HStack(spacing: 4) {
            ForEach(visibleDetailTabs) { tab in
                let selected = (detailTab == tab)
                TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                    withAnimation(Theme.snappy) {
                        detailTab = tab
                    }
                } label: {
                    Text(tab.title.uppercased())
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(0.6)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.11))
                                    .matchedGeometryEffect(id: "detailTabPill", in: tabNamespace)
                            }
                        }
                        .foregroundStyle(selected ? Theme.fg : Theme.dim)
                }
            }
        }
    }

    // MARK: - Destination Connections (Trainboard)

    private var connectionsSection: some View {
        let destName = activeMetrics.destinationLabel
        return VStack(alignment: .leading, spacing: 6) {
            Text(L10n.connectionsAt(destName).uppercased())
                .font(.system(size: 8.5, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(Theme.dim)

            if tracker.destinationConnections.isEmpty {
                Text(L10n.noConnections)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dim)
                    .padding(.vertical, 8)
            } else {
                ForEach(tracker.destinationConnections) { dep in
                    HStack(spacing: 8) {
                        Text(dep.scheduledTime)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.fg)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(dep.destination)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Theme.fg)
                                .lineLimit(1)
                            Text(dep.trainLabel)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.dim)
                        }

                        Spacer()

                        if dep.delayMinutes > 0 {
                            Text("+\(dep.delayMinutes)'")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Theme.warnYellow)
                        }

                        if let plat = dep.platform {
                            Text(L10n.platform(plat))
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Onboard Menu & Bar / Trolley

    private var menuSection: some View {
        let services = tracker.onboardServices
        let availableCount = services.barMenu.filter(\.available).count

        return VStack(alignment: .leading, spacing: 8) {
            if let bar = services.bar {
                onboardServiceRow(
                    icon: "cup.and.saucer.fill",
                    title: L10n.barCar,
                    detail: barDetail(bar),
                    tint: barTint(bar.level)
                )
            }

            if let trolley = services.trolley {
                let trolleyDetail: String = {
                    if let next = trolley.nextCoachNumber, next > 0, next != trolley.coachNumber {
                        return "\(L10n.inCoach(trolley.coachNumber)) → \(next)"
                    }
                    return L10n.inCoach(trolley.coachNumber)
                }()
                onboardServiceRow(
                    icon: "cart.fill",
                    title: L10n.foodTrolley,
                    detail: trolleyDetail,
                    tint: Theme.okGreen
                )
            }

            if !services.barMenu.isEmpty {
                VStack(spacing: 6) {
                    HStack {
                        Text(L10n.barMenuTitle.uppercased())
                            .font(.system(size: 8.5, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(Theme.dim)
                        Spacer()
                        Text(L10n.barAvailableCount(availableCount, services.barMenu.count))
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.okGreen)
                    }

                    ForEach(services.barMenu) { item in
                        HStack(spacing: 7) {
                            Circle()
                                .fill(item.available ? Theme.okGreen : Theme.dim.opacity(0.4))
                                .frame(width: 5, height: 5)

                            Text(item.name)
                                .font(.system(size: 10.5, weight: item.available ? .medium : .regular))
                                .foregroundStyle(item.available ? Theme.fg : Theme.dim.opacity(0.55))
                                .strikethrough(!item.available)
                                .lineLimit(1)

                            Spacer()

                            if !item.available {
                                Text(L10n.soldOut.uppercased())
                                    .font(.system(size: 7.5, weight: .bold))
                                    .tracking(0.4)
                                    .foregroundStyle(Theme.warnYellow)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Theme.warnYellow.opacity(0.14), in: Capsule())
                            } else if let price = item.formattedPrice {
                                Text(price)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Theme.dim)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: 1)
                )
            }
        }
    }

    // MARK: - Trip Stats (Vmax / Avg / Altitude / Wi-Fi / Nearby POI)

    private var statsSection: some View {
        let stats = tracker.tripStats
        let services = tracker.onboardServices

        return VStack(spacing: 8) {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                statCard(
                    value: stats.maxSpeedKmh > 0 ? "\(stats.maxSpeedKmh) km/h" : "—",
                    label: L10n.statMaxSpeed
                )
                statCard(
                    value: stats.averageSpeedKmh > 0 ? "\(stats.averageSpeedKmh) km/h" : "—",
                    label: L10n.statAvgSpeed
                )
                statCard(
                    value: stats.altitudeMeters.map { "\($0) m" } ?? "—",
                    label: L10n.statAltitude
                )
                statCard(
                    value: stats.traveledDistanceKm.map { "\($0) km" } ?? "—",
                    label: L10n.statTraveled
                )
            }

            if let devices = stats.connectedDevices, devices > 0 {
                onboardServiceRow(
                    icon: "wifi",
                    title: L10n.wifiDevicesTitle(for: snapshot.portalKind),
                    detail: L10n.wifiDevicesCount(devices),
                    tint: Theme.dim
                )
            }

            if let poi = services.nearbyPOI {
                let side = poi.windowSide(
                    fromLatitude: snapshot.latitude,
                    longitude: snapshot.longitude,
                    heading: snapshot.effectiveHeading
                )
                nearbyPOIRow(poi: poi, side: side)
            }
        }
    }

    private func nearbyPOIRow(poi: NearbyPOI, side: WindowSide?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.dim)
                .frame(width: 14)

            Text(L10n.nearbyLabel)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.dim)

            Spacer()

            Text(poi.name)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Theme.fg)
                .lineLimit(1)

            if let side {
                Text(side == .left ? L10n.windowLeft : L10n.windowRight)
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .tracking(0.4)
                    .foregroundStyle(accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(accent.opacity(0.16), in: Capsule())
                    .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    private func barDetail(_ bar: BarAttendanceInfo) -> String {
        let base: String = switch bar.level {
        case .closed: L10n.barClosed
        case .low: L10n.barCalm
        case .moderate: L10n.barModerate
        case .high: L10n.barBusy
        }
        if let wait = bar.waitingMinutes, wait > 0, bar.level != .closed {
            return "\(base) · ~\(wait) min"
        }
        return base
    }

    private func barTint(_ level: BarCrowdLevel) -> Color {
        switch level {
        case .closed: return Theme.dim
        case .low: return Theme.okGreen
        case .moderate: return Theme.warnYellow
        case .high: return Theme.longDistance
        }
    }

    private func onboardServiceRow(icon: String, title: String, detail: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 14)

            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.dim)

            Spacer()

            Text(detail)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Theme.fg)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    private func statCard(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Theme.fg)
            Text(label)
                .font(.system(size: 8.5, weight: .medium))
                .tracking(0.6)
                .foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    // MARK: - Stops Timeline (each stop staggers by 14 ms)

    private var stopsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(snapshot.stops.enumerated()), id: \.element.id) { index, stop in
                let isNext = snapshot.nextStopIndex == index
                let isPassed = snapshot.nextStopIndex.map { index < $0 } ?? false
                let isLast = index == snapshot.stops.count - 1
                let isPersonalDest = personalDestIndex == index
                let isAfterPersonalDest = (scope == .personal) && (personalDestIndex.map { index > $0 } ?? false)

                TactileRippleButton(cornerRadius: 6, rippleColor: accent) {
                    if index > 0 {
                        withAnimation(Theme.snappy) {
                            if isLast {
                                scope = .global
                            } else if isPersonalDest && scope == .personal {
                                scope = .global
                            } else {
                                tracker.personalDestinationCode = stop.code
                                scope = .personal
                            }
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

                        Spacer()

                        if index > 0, !isLast, let dwell = stop.dwellMinutes, dwell > 0 {
                            let muted = isPassed || isAfterPersonalDest
                            HStack(spacing: 2.5) {
                                Image(systemName: "pause.fill")
                                    .font(.system(size: 6.5, weight: .bold))
                                Text("\(dwell)'")
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            }
                            .foregroundStyle(muted ? Theme.dim.opacity(0.45) : Theme.fg.opacity(0.88))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(muted ? 0.04 : 0.12), in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.white.opacity(muted ? 0.06 : 0.18), lineWidth: 0.75)
                            )
                            .fixedSize()
                            .help(L10n.dwellHelp(dwell))
                            .accessibilityLabel(L10n.dwellHelp(dwell))
                        }

                        if stop.delayMinutes > 0 {
                            Text("+\(stop.delayMinutes)'")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle((isPassed || isAfterPersonalDest) ? Theme.warnYellow.opacity(0.45) : Theme.warnYellow)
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
                .help(index > 0 ? L10n.helpSetDestination : "")
            }
        }
        .overlay(alignment: .topLeading) {
            if let pos = snapshot.liveTimelinePosition {
                Circle()
                    .fill(.white)
                    .frame(width: 7, height: 7)
                    .shadow(color: .white.opacity(0.9), radius: 4)
                    .position(x: 9, y: CGFloat(pos) * 25.0 + 12.5)
                    .allowsHitTesting(false)
                    .animation(Theme.easeOutCubic, value: pos)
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
        let active = isPersonalDest || (isNext && snapshot.liveTimelinePosition == nil)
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
            return L10n.offlineDeniedTitle
        case .noWifiAndCalendarNotAuthorized:
            return L10n.offlineNotAuthTitle
        case .noWifiAndNoCalendarEvent:
            return L10n.offlineNoEventTitle
        }
    }

    private var subtitle: String {
        switch reason {
        case .noWifiAndCalendarDenied:
            return L10n.offlineDeniedSubtitle
        case .noWifiAndCalendarNotAuthorized:
            return L10n.offlineNotAuthSubtitle
        case .noWifiAndNoCalendarEvent:
            return L10n.offlineNoEventSubtitle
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
                    Text(L10n.allowCalendar)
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
                    Text(L10n.openSettings)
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

// MARK: - Update Banner

private struct UpdateBanner: View {
    let update: AppUpdateInfo

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(Theme.highspeed)

            Text(L10n.updateAvailable(update.version))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.fg)

            Spacer()

            TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                NSWorkspace.shared.open(update.downloadURL)
            } label: {
                Text(L10n.updateButton)
                    .font(.system(size: 8.5, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Theme.highspeed)
                    )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Theme.highspeed.opacity(0.08))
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
                            Label(style.title, systemImage: "checkmark")
                        } else {
                            Text(style.title)
                        }
                    }
                }

                Divider()

                Button {
                    tracker.arrivalAlertEnabled.toggle()
                } label: {
                    if tracker.arrivalAlertEnabled {
                        Label(L10n.arrivalAlertMenu, systemImage: "checkmark")
                    } else {
                        Text(L10n.arrivalAlertMenu)
                    }
                }

                Button {
                    tracker.toggleLaunchAtLogin()
                } label: {
                    if tracker.launchAtLoginEnabled {
                        Label(L10n.launchAtLoginMenu, systemImage: "checkmark")
                    } else {
                        Text(L10n.launchAtLoginMenu)
                    }
                }

                Button {
                    tracker.autoHideWhenIdle.toggle()
                } label: {
                    if tracker.autoHideWhenIdle {
                        Label(L10n.autoHideMenu, systemImage: "checkmark")
                    } else {
                        Text(L10n.autoHideMenu)
                    }
                }

                Menu(L10n.calendarLookaheadMenu) {
                    ForEach(CalendarLookahead.allCases) { option in
                        Button {
                            tracker.calendarLookahead = option
                        } label: {
                            if tracker.calendarLookahead == option {
                                Label(option.title, systemImage: "checkmark")
                            } else {
                                Text(option.title)
                            }
                        }
                    }
                }

                Divider()

                Button {
                    Task { await tracker.checkForUpdates(force: true) }
                } label: {
                    Text(L10n.checkUpdatesMenu)
                }

                Button {
                    if let url = URL(string: "https://github.com/mosdevstudio/railbar/issues/new/choose") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Text(L10n.feedbackMenu)
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.dim)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L10n.helpMenuBarDisplay)

            Spacer()

            TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                Task { await tracker.refreshNow() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 24, height: 22)
            }
            .help(L10n.helpRefresh)

            TactileRippleButton(cornerRadius: 6, rippleColor: .white) {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 24, height: 22)
            }
            .help(L10n.helpQuit)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
    }
}
