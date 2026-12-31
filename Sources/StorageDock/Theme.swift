import SwiftUI
import AppKit
import CoreImage

enum DockTheme: String, CaseIterable {
    case solid, glass, frosted, match
    var label: String {
        switch self {
        case .solid: return "Solid"
        case .glass: return "Glass"
        case .frosted: return "Frosted"
        case .match: return "Match"
        }
    }
}

/// The desktop wallpaper's color where the dock sits, darkened enough to keep white text readable.
@MainActor
final class WallpaperTint: ObservableObject {
    @Published var color = Color(white: 0.07)
    private var timer: Timer?
    private let ci = CIContext(options: [.workingColorSpace: NSNull()])

    init() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.sampleAgain() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sampleAgain() }
        }
    }

    private var lastRegion: (DockStyle, DockSide) = (.edge, .right)

    func sampleAgain() { sample(style: lastRegion.0, side: lastRegion.1) }

    /// Averages the strip of wallpaper under the dock.
    func sample(style: DockStyle, side: DockSide) {
        lastRegion = (style, side)
        guard let screen = NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let image = CIImage(contentsOf: url) else { return }
        let e = image.extent
        let strip: CGRect
        switch style {
        case .island: strip = CGRect(x: e.midX - e.width * 0.15, y: e.maxY - e.height * 0.12, width: e.width * 0.3, height: e.height * 0.12)
        case .edge:
            let w = e.width * 0.12
            strip = CGRect(x: side == .right ? e.maxX - w : e.minX, y: e.minY, width: w, height: e.height)
        }
        guard let avg = CIFilter(name: "CIAreaAverage",
                                 parameters: [kCIInputImageKey: image, kCIInputExtentKey: CIVector(cgRect: strip)])?.outputImage
        else { return }
        var px = [UInt8](repeating: 0, count: 4)
        ci.render(avg, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                  format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var r = Double(px[0]) / 255, g = Double(px[1]) / 255, b = Double(px[2]) / 255
        // Keep white text legible: cap brightness, keep the hue.
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let cap = 0.32
        if lum > cap { let k = cap / lum; r *= k; g *= k; b *= k }
        withAnimation(.easeInOut(duration: 0.6)) { color = Color(red: r, green: g, blue: b) }
    }
}

/// Blur of whatever is behind the window.
struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// The surface the dock is made of, for the chosen theme. Fills its frame; mask it to shape it.
struct ThemeSurface: View {
    let theme: DockTheme
    let tint: Color

    var body: some View {
        switch theme {
        case .solid:
            Color(white: 0.07)
        case .match:
            tint
        case .frosted:
            ZStack {
                BehindWindowBlur()
                Color.black.opacity(0.22)
            }
        case .glass:
            if #available(macOS 26.0, *) {
                Color.black.opacity(0.16).glassEffect(.clear, in: Rectangle())
            } else {
                Color.white.opacity(0.06).overlay(Color.black.opacity(0.18))
            }
        }
    }
}
