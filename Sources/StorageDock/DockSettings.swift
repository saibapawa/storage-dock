import Foundation
import ServiceManagement

enum DockSide: String, CaseIterable { case right, left }
enum DockStyle: String, CaseIterable { case edge, island }

/// Which panel is open.
enum Selection: Equatable { case overview, category(String), settings }

/// Saved preferences.
@MainActor
final class DockSettings: ObservableObject {
    private let d: UserDefaults

    @Published var visible: Bool { didSet { d.set(visible, forKey: "visible") } }
    @Published var autoHide: Bool { didSet { d.set(autoHide, forKey: "autoHide") } }
    @Published var side: DockSide { didSet { d.set(side.rawValue, forKey: "side") } }
    @Published var style: DockStyle { didSet { d.set(style.rawValue, forKey: "style") } }
    @Published var theme: DockTheme { didSet { d.set(theme.rawValue, forKey: "theme") } }
    /// Vertical center of the edge dock, 0 (bottom) to 1 (top) of the screen.
    @Published var position: Double { didSet { d.set(position, forKey: "position") } }
    @Published var loginError: String?

    init(defaults: UserDefaults = .standard) {
        d = defaults
        d.register(defaults: ["visible": true, "autoHide": false, "side": "right", "style": "edge", "theme": "solid", "position": 0.5])
        visible = d.bool(forKey: "visible")
        autoHide = d.bool(forKey: "autoHide")
        side = DockSide(rawValue: d.string(forKey: "side") ?? "") ?? .right
        style = DockStyle(rawValue: d.string(forKey: "style") ?? "") ?? .edge
        position = d.double(forKey: "position")
        theme = DockTheme(rawValue: d.string(forKey: "theme") ?? "") ?? .solid
    }

    var startAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                loginError = nil
            } catch {
                loginError = "Couldn't change this. Move StorageDock.app to Applications and try again."
            }
        }
    }
}

/// Live state shared by the window and the view.
@MainActor
final class DockState: ObservableObject {
    @Published var selection: Selection?
    @Published var hovering = false
    @Published var dragging = false
}
