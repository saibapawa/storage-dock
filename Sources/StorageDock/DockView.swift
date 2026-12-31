import SwiftUI
import AppKit

/// Motion tokens. Critically damped by default; bounce only where a gesture carried momentum.
enum Motion {
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var panel: Animation { reduce ? .easeInOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 1.0) }
    static var hover: Animation { reduce ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.72) }
    static var press: Animation { .spring(response: 0.18, dampingFraction: 1.0) }
}

/// Materializes content: blur and opacity arrive together.
struct Materialize: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content.blur(radius: on ? 0 : (Motion.reduce ? 0 : 8)).opacity(on ? 1 : 0)
    }
}

/// Instant feedback on press, before release.
struct BubblePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

enum DockLayout {
    static let barWidth: CGFloat = 64
    static let panelWidth: CGFloat = 340
    static let gap: CGFloat = 10
    static let bubble: CGFloat = 44
    static let spacing: CGFloat = 16
    static let barPad: CGFloat = 18
    static let nubSpace: CGFloat = 34
    static let sliver: CGFloat = 18
    static let tabHeight: CGFloat = 64
    static let miniWidth: CGFloat = 160
    static var miniHeight: CGFloat = 24
    static let pillHeight: CGFloat = 64
    static let islandPanelHeight: CGFloat = 470
    static var expandedWidth: CGFloat { barWidth + gap + panelWidth + 12 }

    static func barHeight(count: Int) -> CGFloat {
        barPad * 2 + CGFloat(count) * bubble + CGFloat(count - 1) * spacing
    }
    static func pillWidth(count: Int) -> CGFloat {
        barPad * 2 + CGFloat(count) * bubble + CGFloat(count - 1) * (spacing - 4)
    }
}

struct DockView: View {
    @ObservedObject var model: StorageModel
    @ObservedObject var settings: DockSettings
    @ObservedObject var state: DockState
    @ObservedObject var tint: WallpaperTint
    /// Called while the handle is dragged, with the mouse's screen y.
    var dragTo: (CGFloat) -> Void
    var dragEnd: (CGFloat) -> Void

    @State private var hovered: String?

    private var bubbleIDs: [String] { ["overview"] + model.categories.map(\.id) + ["settings"] }
    private var hidden: Bool { settings.autoHide && !state.hovering && state.selection == nil && !state.dragging }
    private var island: Bool { settings.style == .island }
    private var right: Bool { settings.side == .right }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let g = Geo(w: w, h: h, island: island, right: right, count: bubbleIDs.count)
            let open = state.selection != nil

            ZStack(alignment: .topLeading) {
                ThemeSurface(theme: settings.theme, tint: tint.color)
                    .mask(
                Canvas { ctx, size in
                    ctx.addFilter(.alphaThreshold(min: 0.5, color: .white))
                    ctx.addFilter(.blur(radius: 9))
                    ctx.drawLayer { l in
                        for tag in ["bar", "edge", "panel"] {
                            if let s = ctx.resolveSymbol(id: tag) { l.draw(s, at: CGPoint(x: size.width / 2, y: size.height / 2)) }
                        }
                    }
                } symbols: {
                    full(w, h) { RoundedRectangle(cornerRadius: 24).frame(width: g.bar.width, height: g.bar.height).position(g.bar.center) }.tag("bar")
                    full(w, h) { Rectangle().frame(width: g.edge.width, height: g.edge.height).position(g.edge.center) }.tag("edge")
                    full(w, h) {
                        RoundedRectangle(cornerRadius: 22)
                            .frame(width: open ? g.panel.width : 40, height: open ? g.panel.height : 40)
                            .position(open ? g.panel.center : g.bubbleCenter(index: originIndex))
                    }.tag("panel")
                }
                    )
                .compositingGroup()
                .shadow(color: .black.opacity(0.35), radius: 14, x: 0, y: 6)
                .allowsHitTesting(false)
                .opacity(hidden ? 0 : 1)

                if hidden && !island {
                    HiddenTab(right: right, theme: settings.theme, tint: tint.color)
                        .position(x: g.x(DockLayout.sliver / 2), y: h / 2)
                        .transition(.opacity)
                }
                if hidden && island {
                    // Its own size, pinned to the top center, never the whole window.
                    IslandMini(free: model.availableBytes.storageString, theme: settings.theme, tint: tint.color)
                        .frame(width: DockLayout.miniWidth, height: DockLayout.miniHeight)
                        .position(x: w / 2, y: DockLayout.miniHeight / 2)
                        .transition(.opacity)
                }

                bubbles
                    .position(g.bubblesCenter)
                    .opacity(hidden ? 0 : 1)

                if !island && !hidden {
                    DragNub(state: state, dragTo: dragTo, dragEnd: dragEnd)
                        .position(x: g.x(DockLayout.barWidth / 2), y: g.bar.maxY + DockLayout.nubSpace / 2 - 4)
                }

                if let sel = state.selection {
                    Group {
                        switch sel {
                        case .overview: OverviewPanel(model: model, open: { toggle(.category($0)) }, close: close)
                        case .category(let id): CategoryPanel(model: model, id: id, back: { toggle(.overview) }, close: close)
                        case .settings: SettingsPanel(settings: settings, close: close)
                        }
                    }
                    .frame(width: g.panel.width - 28, height: g.panel.height - 28)
                    .position(g.panel.center)
                    .transition(.modifier(active: Materialize(on: false), identity: Materialize(on: true))
                        .combined(with: .scale(scale: Motion.reduce ? 1 : 0.94, anchor: island ? .top : (right ? .trailing : .leading))))
                }

                if let id = hovered, state.selection == nil, let i = bubbleIDs.firstIndex(of: id) {
                    Text(tooltip(for: id))
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(Color(white: 0.09)).shadow(color: .black.opacity(0.3), radius: 6, y: 3))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.08)))
                        .foregroundStyle(.white)
                        .transition(.opacity)
                        .fixedSize()
                        .position(g.tooltip(index: i))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onHover { state.hovering = $0 }
        }
        .preferredColorScheme(.dark)
        .animation(Motion.panel, value: hidden)
    }

    @ViewBuilder private var bubbles: some View {
        let items = Group {
            bubble(id: "overview", symbol: "internaldrive.fill", color: .gray) { toggle(.overview) }
            ForEach(model.categories) { c in
                bubble(id: c.id, symbol: c.symbol, color: c.color) { toggle(.category(c.id)) }
            }
            bubble(id: "settings", symbol: "gearshape.fill", color: Color(white: 0.28)) { toggle(.settings) }
        }
        if island {
            HStack(spacing: DockLayout.spacing - 4) { items }.frame(height: DockLayout.pillHeight)
        } else {
            VStack(spacing: DockLayout.spacing) { items }.frame(width: DockLayout.barWidth)
        }
    }

    private func full<V: View>(_ w: CGFloat, _ h: CGFloat, @ViewBuilder _ v: () -> V) -> some View {
        ZStack { v() }.frame(width: w, height: h)
    }

    private func tooltip(for id: String) -> String {
        switch id {
        case "overview": return "Macintosh HD · \(model.availableBytes.storageString) free"
        case "settings": return "Dock settings"
        default:
            guard let c = model.categories.first(where: { $0.id == id }) else { return "" }
            return "\(c.name) · \(c.loading ? "measuring…" : c.bytes.storageString)"
        }
    }

    private func bubble(id: String, symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        let active: Bool = {
            switch state.selection {
            case .overview: return id == "overview"
            case .category(let c): return id == c
            case .settings: return id == "settings"
            case nil: return false
            }
        }()
        return Button(action: action) {
            ZStack {
                Circle().fill(color.gradient)
                Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0)],
                                                     startPoint: .top, endPoint: .center), lineWidth: 1)
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    .opacity(measuring(id) ? 0.5 : 1)
            }
            .frame(width: DockLayout.bubble, height: DockLayout.bubble)
            .overlay(Circle().stroke(.white.opacity(active ? 0.85 : 0), lineWidth: 1.5).padding(-3.5))
            .scaleEffect(magnification(id))
            .animation(Motion.hover, value: hovered)
            .animation(Motion.panel, value: active)
        }
        .buttonStyle(BubblePress())
        .onHover { hovered = $0 ? id : (hovered == id ? nil : hovered) }
        .accessibilityLabel(tooltip(for: id))
    }

    private func measuring(_ id: String) -> Bool {
        model.categories.first { $0.id == id }?.loading ?? false
    }

    /// Dock-style magnification: the hovered bubble grows, its neighbors lean in a little.
    private func magnification(_ id: String) -> CGFloat {
        guard let h = hovered, let a = bubbleIDs.firstIndex(of: h), let b = bubbleIDs.firstIndex(of: id) else { return 1 }
        switch abs(a - b) { case 0: return 1.16; case 1: return 1.05; default: return 1 }
    }

    /// Which bubble the open panel grows out of.
    private var originIndex: Int {
        switch state.selection {
        case .category(let c): return bubbleIDs.firstIndex(of: c) ?? 0
        case .settings: return bubbleIDs.count - 1
        default: return 0
        }
    }

    private func toggle(_ s: Selection) {
        if state.selection == s { close(); return }
        withAnimation(Motion.panel) { state.selection = s }
    }

    private func close() {
        withAnimation(Motion.panel) { state.selection = nil }
    }
}

/// Positions of every shape, for either the edge dock or the island.
struct Geo {
    let w: CGFloat, h: CGFloat, island: Bool, right: Bool, count: Int

    /// x measured from the docked edge.
    func x(_ fromEdge: CGFloat) -> CGFloat { right ? w - fromEdge : fromEdge }

    private var barH: CGFloat { DockLayout.barHeight(count: count) }
    private var barTop: CGFloat { (h - barH - DockLayout.nubSpace) / 2 }
    private var pillW: CGFloat { DockLayout.pillWidth(count: count) }

    var bar: CGRect {
        if island {
            return CGRect(x: w / 2 - pillW / 2, y: -30, width: pillW, height: DockLayout.pillHeight + 30)
        }
        let bw = DockLayout.barWidth + 30
        return CGRect(x: x(DockLayout.barWidth / 2 - 15) - bw / 2, y: barTop, width: bw, height: barH)
    }
    var edge: CGRect {
        island ? CGRect(x: w / 2 - pillW / 2 - 30, y: -10, width: pillW + 60, height: 14)
               : CGRect(x: x(4) - 7, y: barTop - 30, width: 14, height: barH + 60)
    }
    var bubblesCenter: CGPoint {
        island ? CGPoint(x: w / 2, y: DockLayout.pillHeight / 2) : CGPoint(x: x(DockLayout.barWidth / 2), y: barTop + barH / 2)
    }
    var panel: CGRect {
        if island {
            let ph = min(DockLayout.islandPanelHeight, h - DockLayout.pillHeight - DockLayout.gap - 8)
            return CGRect(x: w / 2 - DockLayout.panelWidth / 2, y: DockLayout.pillHeight + DockLayout.gap - 6,
                          width: DockLayout.panelWidth, height: ph)
        }
        let ph = min(h - 40, 480)
        let top = max(20, min(h - ph - 20, barTop))
        let cx = x(DockLayout.barWidth + DockLayout.gap + DockLayout.panelWidth / 2 - 6)
        return CGRect(x: cx - DockLayout.panelWidth / 2, y: top, width: DockLayout.panelWidth, height: ph)
    }
    func bubbleCenter(index i: Int) -> CGPoint {
        if island {
            let x0 = w / 2 - pillW / 2 + DockLayout.barPad + DockLayout.bubble / 2
            return CGPoint(x: x0 + CGFloat(i) * (DockLayout.bubble + DockLayout.spacing - 4), y: DockLayout.pillHeight / 2)
        }
        return CGPoint(x: x(DockLayout.barWidth / 2),
                       y: barTop + DockLayout.barPad + DockLayout.bubble / 2 + CGFloat(i) * (DockLayout.bubble + DockLayout.spacing))
    }

    func tooltip(index i: Int) -> CGPoint {
        if island {
            let x0 = w / 2 - pillW / 2 + DockLayout.barPad + DockLayout.bubble / 2
            return CGPoint(x: x0 + CGFloat(i) * (DockLayout.bubble + DockLayout.spacing - 4), y: DockLayout.pillHeight + 18)
        }
        return CGPoint(x: x(DockLayout.barWidth + 80),
                       y: barTop + DockLayout.barPad + DockLayout.bubble / 2 + CGFloat(i) * (DockLayout.bubble + DockLayout.spacing))
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

/// Click and hold, then drag to move the dock up or down.
struct DragNub: View {
    @ObservedObject var state: DockState
    var dragTo: (CGFloat) -> Void
    var dragEnd: (CGFloat) -> Void
    @State private var last: (y: CGFloat, t: TimeInterval) = (0, 0)
    @State private var velocity: CGFloat = 0
    @State private var hover = false

    var body: some View {
        Capsule()
            .fill(Color.white.opacity(state.dragging ? 0.9 : hover ? 0.6 : 0.35))
            .frame(width: state.dragging ? 34 : 26, height: 5)
            .frame(width: 54, height: 24)
            .contentShape(Rectangle())
            .onHover { h in
                hover = h
                if h { NSCursor.openHand.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { _ in
                        let y = NSEvent.mouseLocation.y, t = ProcessInfo.processInfo.systemUptime
                        if !state.dragging {
                            state.dragging = true
                            velocity = 0
                            NSCursor.closedHand.push()
                        } else if t - last.t > 0.001 {
                            // Smoothed points-per-second, for the throw at release.
                            velocity = velocity * 0.4 + (y - last.y) / CGFloat(t - last.t) * 0.6
                        }
                        last = (y, t)
                        dragTo(y)
                    }
                    .onEnded { _ in
                        let stale = ProcessInfo.processInfo.systemUptime - last.t > 0.08
                        dragEnd(stale ? 0 : velocity)
                        state.dragging = false
                        NSCursor.pop()
                    }
            )
            .animation(.easeOut(duration: 0.15), value: state.dragging)
            .accessibilityLabel("Drag to move the dock")
    }
}

/// The small pill left at the top of the screen while the island is auto-hidden.
struct IslandMini: View {
    let free: String
    let theme: DockTheme
    let tint: Color
    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 12,
                                           bottomTrailingRadius: 12, topTrailingRadius: 0)
        HStack(spacing: 6) {
            Image(systemName: "internaldrive.fill").font(.system(size: 11, weight: .semibold))
            Text("\(free) free").font(.system(size: 11, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ThemeSurface(theme: theme, tint: tint).clipShape(shape))
        .accessibilityLabel("Show StorageDock, \(free) free")
    }
}

/// The small tab left on the screen edge while the dock is auto-hidden.
struct HiddenTab: View {
    let right: Bool
    let theme: DockTheme
    let tint: Color
    var body: some View {
        ThemeSurface(theme: theme, tint: tint)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: right ? 9 : 0, bottomLeadingRadius: right ? 9 : 0,
                                              bottomTrailingRadius: right ? 0 : 9, topTrailingRadius: right ? 0 : 9))
            .overlay(
                UnevenRoundedRectangle(topLeadingRadius: right ? 9 : 0, bottomLeadingRadius: right ? 9 : 0,
                                       bottomTrailingRadius: right ? 0 : 9, topTrailingRadius: right ? 0 : 9)
                    .stroke(Color.white.opacity(0.18), lineWidth: 1)
            )
            .overlay(
                Image(systemName: right ? "chevron.compact.left" : "chevron.compact.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
            )
            .frame(width: DockLayout.sliver, height: DockLayout.tabHeight)
            .accessibilityLabel("Show StorageDock")
    }
}

// MARK: - Settings

struct SettingsPanel: View {
    @ObservedObject var settings: DockSettings
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "gearshape").foregroundStyle(.secondary)
                Text("Dock settings").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary)
            }

            group("Style") {
                Picker("", selection: $settings.style) {
                    Text("Edge dock").tag(DockStyle.edge)
                    Text("Dynamic Island").tag(DockStyle.island)
                }
                .pickerStyle(.segmented).labelsHidden()
            }

            group("Theme") {
                Picker("", selection: $settings.theme) {
                    ForEach(DockTheme.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Text(themeNote).font(.system(size: 11)).foregroundStyle(.secondary)
            }

            group("Placement") {
                Picker("", selection: $settings.side) {
                    Text("Left").tag(DockSide.left)
                    Text("Right").tag(DockSide.right)
                }
                .pickerStyle(.segmented).labelsHidden()
                .disabled(settings.style == .island)
                if settings.style == .island {
                    Text("The island sits at the top center of the screen.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 10) {
                Toggle(isOn: $settings.visible) { switchLabel("Show dock") }
                Toggle(isOn: $settings.autoHide) { switchLabel("Auto-hide") }
                Toggle(isOn: Binding(get: { settings.startAtLogin }, set: { settings.startAtLogin = $0 })) { switchLabel("Start at login") }
            }
            .toggleStyle(.switch)
            .font(.system(size: 13))

            if let e = settings.loginError {
                Text(e).font(.system(size: 11)).foregroundStyle(.orange)
            }
            Spacer()
            Text("Turned the dock off? Bring it back from the drive icon in the menu bar.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Quit StorageDock") { NSApp.terminate(nil) }
            }
        }
        .foregroundStyle(.white)
    }

    /// Fills the row, so the switches line up on the right.
    private func switchLabel(_ title: String) -> some View {
        Text(title).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var themeNote: String {
        switch settings.theme {
        case .solid: return "Opaque black."
        case .glass: return "Clear glass. The desktop shows through."
        case .frosted: return "Blurs whatever is behind the dock."
        case .match: return "Takes its color from your wallpaper."
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            c()
        }
    }
}

// MARK: - Overview

struct OverviewPanel: View {
    @ObservedObject var model: StorageModel
    var open: (String) -> Void
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header(title: "Macintosh HD", close: close)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(model.availableBytes.storageString.split(separator: " ").first.map(String.init) ?? "")
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .tracking(-1.2)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text((model.availableBytes.storageString.split(separator: " ").last.map(String.init) ?? "") + " available")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            }
            UsageBar(model: model).frame(height: 10)
            Text("\(model.usedBytes.storageString) of \(model.totalBytes.storageString) used")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Divider().opacity(0.3)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.categories.sorted { $0.bytes > $1.bytes }) { c in
                        Button { open(c.id) } label: {
                            HStack {
                                Circle().fill(c.color).frame(width: 8, height: 8)
                                Text(c.name)
                                Spacer()
                                Text(c.loading ? "measuring…" : c.bytes.storageString).foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 7).padding(.horizontal, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowStyle())
                    }
                    HStack {
                        Circle().fill(Color(white: 0.45)).frame(width: 8, height: 8)
                        Text("System Data and macOS")
                        Spacer()
                        Text(model.systemDataBytes.storageString).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 7).padding(.horizontal, 8)
                }
                .font(.system(size: 13))
            }
            Divider().opacity(0.3)
            HStack(spacing: 6) {
                Circle().fill(model.memoryPressure == "normal" ? .green : model.memoryPressure == "elevated" ? .yellow : .red)
                    .frame(width: 7, height: 7)
                Text(String(format: "Memory %.1f of %.0f GB · pressure %@",
                            model.memoryUsed / 1_073_741_824, model.memoryTotal / 1_073_741_824, model.memoryPressure))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.white)
    }
}

struct UsageBar: View {
    @ObservedObject var model: StorageModel
    var body: some View {
        GeometryReader { g in
            let total = max(Double(model.totalBytes), 1)
            HStack(spacing: 1) {
                ForEach(model.categories.sorted { $0.bytes > $1.bytes }) { c in
                    c.color.frame(width: g.size.width * Double(c.bytes) / total)
                }
                Color(white: 0.5).frame(width: g.size.width * Double(model.systemDataBytes) / total)
                Spacer(minLength: 0)
            }
            .background(Color(white: 0.22))
            .clipShape(Capsule())
            .animation(.easeOut(duration: 0.4), value: model.usedBytes)
        }
    }
}

// MARK: - Category

struct CategoryPanel: View {
    @ObservedObject var model: StorageModel
    let id: String
    var back: () -> Void
    var close: () -> Void

    @State private var selected = Set<UUID>()
    @State private var confirming = false
    @State private var message: String?
    @State private var hoverRow: UUID?
    @State private var undo: [(original: URL, trashed: URL)] = []
    @State private var undoTask: DispatchWorkItem?

    private var cat: StorageCategory? { model.categories.first { $0.id == id } }

    var body: some View {
        if let c = cat {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button(action: back) { Image(systemName: "chevron.left") }.buttonStyle(.plain)
                    Image(systemName: c.symbol).foregroundStyle(c.color)
                    Text(c.name).font(.system(size: 15, weight: .semibold))
                    Text(c.loading ? "measuring…" : c.bytes.storageString).foregroundStyle(.secondary)
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Name"); Spacer()
                    Text("Last opened").frame(width: 78, alignment: .leading)
                    Text("Size").frame(width: 64, alignment: .trailing)
                }
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 8)

                if c.loading && c.items.isEmpty {
                    Spacer(); HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }; Spacer()
                } else {
                    if c.items.isEmpty {
                        Spacer()
                        Text("This folder is empty.").font(.system(size: 12)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                        Spacer()
                    } else {
                    ScrollView {
                        VStack(spacing: 1) {
                            ForEach(c.items) { it in row(it, tint: c.color) }
                        }
                    }
                    .scrollIndicators(.never)
                    }
                }
                if let err = c.error {
                    Text(err).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let m = message { Text(m).font(.system(size: 11)).foregroundStyle(.orange) }
                footer(c)
            }
            .foregroundStyle(.white)
            .onChange(of: id) { selected.removeAll(); confirming = false; message = nil }
        }
    }

    private func row(_ it: StorageItem, tint: Color) -> some View {
        let on = selected.contains(it.id)
        return HStack {
            Image(nsImage: NSWorkspace.shared.icon(forFile: it.url.path)).resizable().frame(width: 16, height: 16)
            Text(it.name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(it.lastOpened.map { $0.formatted(.dateTime.month(.twoDigits).day(.twoDigits).year(.twoDigits)) } ?? "—")
                .frame(width: 78, alignment: .leading).foregroundStyle(on ? .white : .secondary)
            Text(it.bytes.storageString).frame(width: 64, alignment: .trailing).monospacedDigit()
        }
        .font(.system(size: 12))
        .padding(.vertical, 5).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(on ? tint.opacity(0.45) : hoverRow == it.id ? Color.white.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onHover { hoverRow = $0 ? it.id : (hoverRow == it.id ? nil : hoverRow) }
        .animation(.easeOut(duration: 0.12), value: hoverRow)
        .onTapGesture {
            confirming = false
            if on { selected.remove(it.id) } else { selected.insert(it.id) }
        }
    }

    @ViewBuilder private func footer(_ c: StorageCategory) -> some View {
        let picks = c.items.filter { selected.contains($0.id) }
        let size = picks.reduce(Int64(0)) { $0 + $1.bytes }
        let locked = picks.first { model.isProtected($0) }
        if let locked, !confirming {
            Text("\(locked.name) is a whole library, so it can't go to the Trash from here. Remove items in the \(c.name) app instead.")
                .font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        if confirming {
            HStack {
                Text("Move \(picks.count) item\(picks.count == 1 ? "" : "s") (\(size.storageString)) to the Trash?")
                    .font(.system(size: 12))
                Spacer()
                Button("Cancel") { confirming = false }
                Button("Move") {
                    let r = model.moveToTrash(picks, in: c.id)
                    message = r.failed.isEmpty ? nil : "Couldn't move \(r.failed.joined(separator: ", ")). It may be in use or protected by macOS."
                    selected.removeAll(); confirming = false
                    showUndo(r.moved)
                }
                .tint(.red).buttonStyle(.borderedProminent)
            }
        } else if !undo.isEmpty {
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Moved \(undo.count) item\(undo.count == 1 ? "" : "s") to the Trash").font(.system(size: 12))
                Spacer()
                Button("Undo") {
                    let failed = model.restore(undo, in: c.id)
                    message = failed.isEmpty ? nil : "Couldn't put back \(failed.joined(separator: ", ")). Look for it in the Trash."
                    undo = []
                }
            }
            .transition(.opacity)
        } else {
            HStack {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(picks.isEmpty ? c.roots.filter { FileManager.default.fileExists(atPath: $0.path) } : picks.map(\.url))
                }
                Spacer()
                if !picks.isEmpty { Text("\(picks.count) selected").font(.system(size: 11)).foregroundStyle(.secondary) }
                Button("Move to Trash") { if !picks.isEmpty { confirming = true } }
                    .disabled(picks.isEmpty || locked != nil)
            }
        }
    }
}

extension CategoryPanel {
    func showUndo(_ moved: [(original: URL, trashed: URL)]) {
        guard !moved.isEmpty else { return }
        undoTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { undo = moved }
        let task = DispatchWorkItem { withAnimation(.easeOut(duration: 0.2)) { undo = [] } }
        undoTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: task)
    }
}

private func header(title: String, close: @escaping () -> Void) -> some View {
    HStack {
        Image(systemName: "internaldrive").foregroundStyle(.secondary)
        Text(title).font(.system(size: 15, weight: .semibold))
        Spacer()
        Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary)
    }
}

struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0)))
    }
}
