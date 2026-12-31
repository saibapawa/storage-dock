import AppKit
import SwiftUI

extension StorageModel {
    /// Made-up numbers and files, so screenshots never show anyone's real ones.
    func loadSample() {
        totalBytes = 994_000_000_000
        availableBytes = 412_000_000_000
        memoryTotal = 16 * 1_073_741_824
        memoryUsed = 9.4 * 1_073_741_824
        let sizes: [String: Int64] = ["apps": 86, "dev": 74, "docs": 58, "downloads": 41, "messages": 12, "photos": 148]
        let files: [(String, Double)] = [("Summer Trip.mov", 14.2), ("macOS Installer.dmg", 12.9), ("Project Archive.zip", 6.3),
                                         ("Podcast Raw.wav", 3.8), ("Slides.key", 1.9), ("Wallpapers.zip", 1.1),
                                         ("Manual.pdf", 0.5), ("Playlist.mp3", 0.3)]
        let day = Date(timeIntervalSince1970: 1_767_225_600)
        for i in categories.indices {
            categories[i].bytes = (sizes[categories[i].id] ?? 0) * 1_000_000_000
            categories[i].loading = false
            categories[i].items = files.enumerated().map { n, f in
                StorageItem(url: URL(fileURLWithPath: "/sample/\(f.0)"), name: f.0, bytes: Int64(f.1 * 1e9),
                            lastOpened: day.addingTimeInterval(Double(-n * 9) * 86_400))
            }
        }
    }
}

/// `StorageDock --render <folder>` draws the README's pictures from sample data.
@MainActor
func renderScreenshots(to folder: URL) {
    let suite = "StorageDock.screenshots"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let shots: [(String, DockStyle, Selection, NSSize)] = [
        ("overview", .edge, .overview, NSSize(width: 470, height: 620)),
        ("category", .edge, .category("downloads"), NSSize(width: 470, height: 620)),
        ("settings", .edge, .settings, NSSize(width: 470, height: 620)),
        ("island", .island, .overview, NSSize(width: 620, height: 580)),
    ]
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, style, selection, size) in shots {
        let settings = DockSettings(defaults: defaults)
        settings.style = style
        let state = DockState()
        state.selection = selection
        let view = ZStack {
            LinearGradient(colors: [Color(red: 0.42, green: 0.55, blue: 0.72), Color(red: 0.85, green: 0.66, blue: 0.56)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            DockView(model: StorageModel(sample: true), settings: settings, state: state, tint: WallpaperTint(),
                     dragTo: { _ in }, dragEnd: { _ in })
        }
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        let file = folder.appendingPathComponent("\(name).png")
        do {
            try rep.representation(using: .png, properties: [:])?.write(to: file)
            print("Wrote \(file.lastPathComponent)")
        } catch { print("Couldn't write \(file.lastPathComponent): \(error.localizedDescription)") }
    }
}
