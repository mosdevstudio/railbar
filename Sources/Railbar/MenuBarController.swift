import AppKit
import SwiftUI
import Observation

private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let tracker = TrainTracker()
    private var statusItem: NSStatusItem?
    private var panel: FloatingPanel?
    private var hostingController: NSHostingController<AnyView>?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var isVisible: Bool = false
    private var isAnimating: Bool = false
    private var animationToken: Int = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupPanel()
        observeMenuBarTitle()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        tracker.temporarilyRevealed = true
        updateStatusButton()
        if !isVisible {
            showPanel()
        }
        return true
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.action = #selector(togglePanel)
            button.target = self
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        }
        statusItem = item
        updateStatusButton()
    }

    private var lastLayoutStateKey: String = ""

    private func observeMenuBarTitle() {
        withObservationTracking {
            _ = tracker.menuBarText
            _ = tracker.state
            _ = tracker.shouldShowMenuBarItem
            _ = tracker.layoutPulse
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateStatusButton()
                let stateKey: String = switch self.tracker.state {
                case .searching: "searching"
                case .offline: "offline"
                case .connected(let s): "connected-\(s.stops.count)-\(self.tracker.layoutPulse)"
                }
                if stateKey != self.lastLayoutStateKey {
                    self.lastLayoutStateKey = stateKey
                    self.resizePanelHeightOnlyIfNeeded()
                }
                self.observeMenuBarTitle()
            }
        }
    }

    private static let activeMenuBarIcon: NSImage = makeMenuBarIcon(filled: true)
    private static let idleMenuBarIcon: NSImage = makeMenuBarIcon(filled: false)

    /// Custom monochrome template icon matching Railbar's high-speed train silhouette.
    private static func makeMenuBarIcon(filled: Bool) -> NSImage {
        let size = NSSize(width: 21, height: 15)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let railY: CGFloat = 2.0
            let left: CGFloat = 1.5
            let bottom: CGFloat = 4.4
            let top: CGFloat = 12.6
            let noseX: CGFloat = 19.5

            // Sleek rail line underneath
            let railPath = CGPath(
                roundedRect: CGRect(x: 1.0, y: railY, width: 18.8, height: 1.25),
                cornerWidth: 0.62,
                cornerHeight: 0.62,
                transform: nil
            )
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(railPath)
            ctx.fillPath()

            // Aerodynamic high-speed train nose silhouette
            let trainPath = CGMutablePath()
            trainPath.move(to: CGPoint(x: left, y: bottom))
            trainPath.addLine(to: CGPoint(x: left, y: top))
            trainPath.addLine(to: CGPoint(x: 11.4, y: top))
            trainPath.addCurve(
                to: CGPoint(x: noseX, y: bottom + 1.4),
                control1: CGPoint(x: 15.2, y: top),
                control2: CGPoint(x: 19.1, y: bottom + 4.3)
            )
            trainPath.addQuadCurve(
                to: CGPoint(x: noseX - 1.4, y: bottom),
                control: CGPoint(x: noseX + 0.1, y: bottom)
            )
            trainPath.closeSubpath()

            if filled {
                // Even-odd fill with panoramic cockpit + window band cutout
                let combined = CGMutablePath()
                combined.addPath(trainPath)

                let windowPath = CGMutablePath()
                windowPath.move(to: CGPoint(x: left + 1.4, y: top - 1.6))
                windowPath.addLine(to: CGPoint(x: 11.8, y: top - 1.6))
                windowPath.addQuadCurve(
                    to: CGPoint(x: 16.0, y: bottom + 2.8),
                    control: CGPoint(x: 14.4, y: top - 1.8)
                )
                windowPath.addLine(to: CGPoint(x: left + 1.4, y: bottom + 2.8))
                windowPath.closeSubpath()
                combined.addPath(windowPath)

                ctx.addPath(combined)
                ctx.fillPath(using: .evenOdd)
            } else {
                ctx.addPath(trainPath)
                ctx.setStrokeColor(NSColor.black.cgColor)
                ctx.setLineWidth(1.35)
                ctx.setLineJoin(.round)
                ctx.strokePath()
            }

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Railbar"
        return image
    }

    private func updateStatusButton() {
        guard let item = statusItem, let button = item.button else { return }
        let visible = tracker.shouldShowMenuBarItem
        item.isVisible = visible
        if !visible && isVisible {
            hidePanel()
        }
        let text = tracker.menuBarText
        button.image = (text == nil) ? Self.idleMenuBarIcon : Self.activeMenuBarIcon
        button.title = text.map { " \($0)" } ?? ""
    }

    // MARK: - Floating Panel

    private func setupPanel() {
        let rootView = AnyView(
            TrainPopoverView(tracker: tracker)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
                )
        )

        let controller = NSHostingController(rootView: rootView)
        controller.view.wantsLayer = true
        controller.view.layer?.backgroundColor = NSColor.clear.cgColor
        hostingController = controller

        let panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 336, height: 420),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentViewController = controller
        panel.alphaValue = 0

        self.panel = panel
    }

    // MARK: - Smooth Open / Close

    @objc private func togglePanel() {
        if isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    private func targetFrame(for panel: NSPanel) -> NSRect {
        guard let button = statusItem?.button,
              let buttonWindow = button.window else {
            return panel.frame
        }

        hostingController?.view.layoutSubtreeIfNeeded()
        let fitting = hostingController?.view.fittingSize ?? NSSize(width: 336, height: 420)
        let width: CGFloat = 336
        let height = max(120, min(680, fitting.height))

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = buttonWindow.convertToScreen(buttonRectInWindow)

        var x = buttonRectOnScreen.midX - width / 2.0
        let y = buttonRectOnScreen.minY - height - 8.0

        if let screen = buttonWindow.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            x = max(visible.minX + 10, min(visible.maxX - width - 10, x))
        }

        return NSRect(x: round(x), y: round(y), width: width, height: round(height))
    }

    private func resizePanelHeightOnlyIfNeeded() {
        guard isVisible, !isAnimating, let panel else { return }
        hostingController?.view.layoutSubtreeIfNeeded()
        let fitting = hostingController?.view.fittingSize ?? panel.frame.size
        let newHeight = round(max(120, min(680, fitting.height)))
        guard abs(newHeight - panel.frame.height) > 4 else { return }

        // Keep horizontal X and top edge strictly pinned so the panel never drifts or jumps
        let topY = panel.frame.maxY
        let next = NSRect(
            x: panel.frame.origin.x,
            y: topY - newHeight,
            width: panel.frame.width,
            height: newHeight
        )

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1.0)
            panel.animator().setFrame(next, display: true)
        }
    }

    private func anchorXFraction(for panelFrame: NSRect) -> CGFloat {
        guard let button = statusItem?.button,
              let buttonWindow = button.window else { return 0.5 }
        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let raw = (buttonRect.midX - panelFrame.minX) / max(panelFrame.width, 1)
        return min(max(raw, 0.08), 0.92)
    }

    private func applyAnchorPoint(_ point: CGPoint, to layer: CALayer) {
        let oldOrigin = layer.frame.origin
        layer.anchorPoint = point
        let newOrigin = layer.frame.origin
        layer.position = CGPoint(
            x: layer.position.x - (newOrigin.x - oldOrigin.x),
            y: layer.position.y - (newOrigin.y - oldOrigin.y)
        )
    }

    private func showPanel() {
        guard let panel else { return }
        animationToken += 1
        let token = animationToken
        isVisible = true
        isAnimating = true

        let finalFrame = targetFrame(for: panel)
        tracker.isPopoverPresented = false
        panel.setFrame(finalFrame, display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.makeKey()
        NSApp.activate(ignoringOtherApps: true)

        installDismissMonitors()

        if let layer = panel.contentView?.layer {
            layer.removeAllAnimations()
            let anchorX = anchorXFraction(for: finalFrame)
            applyAnchorPoint(CGPoint(x: anchorX, y: 1.0), to: layer)

            let easeOutCubic = CAMediaTimingFunction(controlPoints: 0.215, 0.61, 0.355, 1.0)

            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.86
            scale.toValue = 1.0

            let opacity = CABasicAnimation(keyPath: "opacity")
            opacity.fromValue = 0.0
            opacity.toValue = 1.0

            let group = CAAnimationGroup()
            group.animations = [scale, opacity]
            group.duration = 0.26
            group.timingFunction = easeOutCubic
            group.fillMode = .backwards

            layer.opacity = 1.0
            layer.transform = CATransform3DIdentity
            layer.add(group, forKey: "popoverOpen")
        }

        DispatchQueue.main.async { [weak self] in
            self?.tracker.isPopoverPresented = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { [weak self] in
            guard let self, self.animationToken == token else { return }
            self.isAnimating = false
        }
    }

    private func hidePanel() {
        guard let panel, isVisible else { return }
        animationToken += 1
        let token = animationToken
        isVisible = false
        isAnimating = true
        tracker.isPopoverPresented = false
        removeDismissMonitors()

        if let layer = panel.contentView?.layer {
            layer.removeAllAnimations()
            let anchorX = anchorXFraction(for: panel.frame)
            applyAnchorPoint(CGPoint(x: anchorX, y: 1.0), to: layer)

            let easeInCubic = CAMediaTimingFunction(controlPoints: 0.55, 0.055, 0.675, 0.19)

            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 1.0
            scale.toValue = 0.88

            let opacity = CABasicAnimation(keyPath: "opacity")
            opacity.fromValue = 1.0
            opacity.toValue = 0.0

            let group = CAAnimationGroup()
            group.animations = [scale, opacity]
            group.duration = 0.17
            group.timingFunction = easeInCubic
            group.fillMode = .forwards
            group.isRemovedOnCompletion = false

            layer.add(group, forKey: "popoverClose")
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) { [weak self] in
            guard let self, self.animationToken == token else { return }
            panel.orderOut(nil)
            panel.contentView?.layer?.removeAllAnimations()
            panel.contentView?.layer?.opacity = 1.0
            panel.contentView?.layer?.transform = CATransform3DIdentity
            self.isAnimating = false
        }
    }

    // MARK: - Outside Click & Escape Dismiss

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let clickPoint = NSEvent.mouseLocation
                if let buttonWindow = self.statusItem?.button?.window,
                   buttonWindow.frame.contains(clickPoint) {
                    return
                }
                if let panel = self.panel, panel.frame.contains(clickPoint) {
                    return
                }
                self.hidePanel()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Escape
                Task { @MainActor [weak self] in
                    self?.hidePanel()
                }
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
    }
}
