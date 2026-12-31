import AppKit
import SwiftUI
import Combine

/// A borderless panel that floats over every Space.
final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var panel: DockPanel!
    let model = StorageModel()
    let settings = DockSettings()
    let state = DockState()
    let tint = WallpaperTint()
    var statusItem: NSStatusItem!
    private var bag = Set<AnyCancellable>()
    private var clickMonitor: Any?
    private var hideWork: DispatchWorkItem?
    private var dragGrab: (mouse: CGFloat, position: Double)?

    func applicationDidFinishLaunching(_ note: Notification) {
        panel = DockPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isMovable = false

        let host = NSHostingView(rootView: DockView(model: model, settings: settings, state: state, tint: tint,
                                                    dragTo: { [weak self] y in self?.drag(to: y) },
                                                    dragEnd: { [weak self] v in self?.dragEnd(velocity: v) }))
        panel.contentView = host

        // Clicking anywhere outside the dock closes the open panel (and lets auto-hide tuck it away).
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state.selection != nil else { return }
                withAnimation(Motion.panel) { self.state.selection = nil }
                self.state.hovering = false
            }
        }

        // Escape closes the open panel.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard e.keyCode == 53, let self, self.state.selection != nil else { return e }
            withAnimation(Motion.panel) { self.state.selection = nil }
            return nil
        }

        // Re-place the window whenever anything that affects its size or spot changes.
        settings.objectWillChange.merge(with: state.objectWillChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.scheduleLayout() }
            .store(in: &bag)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.layout() }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "internaldrive", accessibilityDescription: "StorageDock")
        let menu = NSMenu()
        menu.addItem(withTitle: "Show or hide dock", action: #selector(toggleDock), keyEquivalent: "d")
        menu.addItem(withTitle: "Dock settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "Rescan", action: #selector(rescan), keyEquivalent: "r")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit StorageDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        // Re-sample the wallpaper when the dock moves to a different edge or style.
        settings.$style.combineLatest(settings.$side)
            .sink { [weak self] style, side in self?.tint.sample(style: style, side: side) }
            .store(in: &bag)

        layout()
    }

    private var isHidden: Bool {
        settings.autoHide && !state.hovering && state.selection == nil && !state.dragging
    }

    /// Shrinking waits for the close animation; growing happens right away.
    private func scheduleLayout() {
        hideWork?.cancel()
        let grow = state.selection != nil || state.hovering || state.dragging
        if grow { layout(); return }
        // Shrink right after the content has faded, so no empty window lingers.
        let work = DispatchWorkItem { [weak self] in self?.layout() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (Motion.reduce ? 0.05 : 0.2), execute: work)
    }

    private var settleUntil = Date.distantPast

    func layout() {
        if Date() < settleUntil { return }
        guard let screen = NSScreen.main else { return }
        if !state.dragging { dragGrab = nil }
        if !settings.visible { panel.orderOut(nil); return }
        let frame = frameFor(screen)
        let open = state.selection != nil
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if open { panel.makeKey() }
    }

    /// Where the window belongs for the current settings and state.
    func frameFor(_ screen: NSScreen? = NSScreen.main) -> NSRect {
        guard let screen else { return panel.frame }
        let sf = screen.frame, vf = screen.visibleFrame
        let open = state.selection != nil
        let count = model.categories.count + 2
        var frame: NSRect

        switch settings.style {
        case .edge:
            let width = isHidden ? DockLayout.sliver : open ? DockLayout.expandedWidth : DockLayout.barWidth + 2
            let barH = DockLayout.barHeight(count: count) + DockLayout.nubSpace
            let height = isHidden ? DockLayout.tabHeight : min(vf.height, max(barH + 40, open ? 560 : 0))
            let center = vf.minY + vf.height * settings.position
            // While dragging, let the rubber band show past the screen edge.
            let y = state.dragging ? center - height / 2 : min(max(center - height / 2, vf.minY), vf.maxY - height)
            let x = settings.side == .right ? sf.maxX - width : sf.minX
            frame = NSRect(x: x, y: y, width: width, height: height)
        case .island:
            let pill = DockLayout.pillWidth(count: count)
            let menuBar = max(24, sf.maxY - vf.maxY)
            DockLayout.miniHeight = menuBar
            if isHidden {
                frame = NSRect(x: sf.midX - DockLayout.miniWidth / 2, y: sf.maxY - menuBar,
                               width: DockLayout.miniWidth, height: menuBar)
                break
            }
            let width = open ? max(pill, DockLayout.panelWidth) + 80 : pill + 60
            let height = open ? DockLayout.pillHeight + DockLayout.gap + DockLayout.islandPanelHeight + 10
                                              : DockLayout.pillHeight + 40
            frame = NSRect(x: sf.midX - width / 2, y: sf.maxY - height, width: width, height: height)
        }
        return frame
    }

    /// Moves the edge dock so its center follows the mouse.
    func drag(to mouseY: CGFloat) {
        guard let vf = NSScreen.main?.visibleFrame else { return }
        if dragGrab == nil || !state.dragging { dragGrab = (mouseY, settings.position) }
        guard let g = dragGrab else { return }
        let p = g.position + Double((mouseY - g.mouse) / vf.height)
        settings.position = rubberBand(p)
        if !state.dragging { dragGrab = nil }
    }

    /// Opening the app again while it's running brings the dock out with the overview open.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.visible = true
        withAnimation(Motion.panel) { state.selection = .overview }
        return false
    }

    /// Past the limits the dock follows the mouse less and less, instead of stopping dead.
    private func rubberBand(_ p: Double, lo: Double = 0.1, hi: Double = 0.9) -> Double {
        func rb(_ x: Double) -> Double { (x * 0.55) / (1 + 0.55 * x * 4) }
        if p < lo { return lo - rb(lo - p) }
        if p > hi { return hi + rb(p - hi) }
        return p
    }

    /// On release, throw the dock toward where the drag was heading, then settle there.
    func dragEnd(velocity: CGFloat) {
        guard let vf = NSScreen.main?.visibleFrame else { return }
        let d = 0.995
        let projected = Double(velocity) / 1000 * d / (1 - d)
        let target = min(max(settings.position + projected / Double(vf.height), 0.1), 0.9)
        dragGrab = nil
        settleUntil = .distantPast
        settings.position = target
        state.dragging = false
        let goal = frameFor()
        settleUntil = Date().addingTimeInterval(0.45)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = Motion.reduce ? 0 : 0.42
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            panel.animator().setFrame(goal, display: true)
        }
    }

    @objc func toggleDock() { settings.visible.toggle() }

    @objc func openSettings() {
        settings.visible = true
        withAnimation(Motion.panel) { state.selection = .settings }
    }

    @objc func rescan() {
        model.refreshVolume()
        model.scanAll()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    if let i = CommandLine.arguments.firstIndex(of: "--render"), i + 1 < CommandLine.arguments.count {
        renderScreenshots(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
        exit(0)
    }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}

