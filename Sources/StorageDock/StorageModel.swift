import Foundation
import SwiftUI
import Darwin

/// One file or folder shown inside a category panel.
struct StorageItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let name: String
    let bytes: Int64
    let lastOpened: Date?
}

/// A bubble on the dock: a storage category backed by one or more folders.
struct StorageCategory: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let color: Color
    let roots: [URL]
    /// List each root's children (true) or each root as a single row (false).
    let listChildren: Bool
    var bytes: Int64 = 0
    var items: [StorageItem] = []
    var loading = true
    var error: String?
}

@MainActor
final class StorageModel: ObservableObject {
    @Published var categories: [StorageCategory]
    @Published var totalBytes: Int64 = 0
    @Published var availableBytes: Int64 = 0
    @Published var memoryUsed: Double = 0
    @Published var memoryTotal: Double = 0
    @Published var memoryPressure = "normal"

    private var timer: Timer?

    /// With `sample`, shows made-up data and never reads the disk.
    init(sample: Bool = false) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        func h(_ p: String) -> URL { home.appendingPathComponent(p) }
        categories = [
            .init(id: "apps", name: "Applications", symbol: "square.grid.2x2.fill", color: .red,
                  roots: [URL(fileURLWithPath: "/Applications"), h("Applications")], listChildren: true),
            .init(id: "dev", name: "Developer", symbol: "hammer.fill", color: .orange,
                  roots: [h("Library/Developer")], listChildren: true),
            .init(id: "docs", name: "Documents", symbol: "doc.fill", color: .yellow,
                  roots: [h("Documents"), h("Desktop")], listChildren: true),
            .init(id: "downloads", name: "Downloads", symbol: "arrow.down.circle.fill", color: .purple,
                  roots: [h("Downloads")], listChildren: true),
            .init(id: "messages", name: "Messages", symbol: "message.fill", color: .green,
                  roots: [h("Library/Messages/Attachments")], listChildren: false),
            .init(id: "photos", name: "Photos", symbol: "photo.fill", color: .blue,
                  roots: [h("Pictures")], listChildren: true),
        ]
        if sample { loadSample(); return }
        refreshVolume()
        refreshMemory()
        scanAll()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshVolume(); self?.refreshMemory() }
        }
    }

    var usedBytes: Int64 { max(0, totalBytes - availableBytes) }
    /// What's left over after the categories: macOS, caches, and everything else.
    var systemDataBytes: Int64 { max(0, usedBytes - categories.reduce(0) { $0 + $1.bytes }) }

    func refreshVolume() {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) {
            totalBytes = Int64(v.volumeTotalCapacity ?? 0)
            availableBytes = v.volumeAvailableCapacityForImportantUsage ?? 0
        }
    }

    func refreshMemory() {
        memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return }
        let page = Double(vm_kernel_page_size)
        let used = Double(stats.active_count + stats.wire_count + stats.compressor_page_count) * page
        memoryUsed = used
        let ratio = used / max(memoryTotal, 1)
        memoryPressure = ratio > 0.9 ? "high" : ratio > 0.75 ? "elevated" : "normal"
    }

    func scanAll() {
        for c in categories { scan(c.id) }
    }

    func scan(_ id: String) {
        guard let idx = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[idx].loading = true
        let cat = categories[idx]
        Task.detached(priority: .utility) {
            let (items, total, err) = Self.measure(cat)
            await MainActor.run {
                guard let i = self.categories.firstIndex(where: { $0.id == id }) else { return }
                self.categories[i].items = items
                self.categories[i].bytes = total
                self.categories[i].error = err
                self.categories[i].loading = false
            }
        }
    }

    nonisolated static func measure(_ cat: StorageCategory) -> ([StorageItem], Int64, String?) {
        let fm = FileManager.default
        var items: [StorageItem] = []
        var denied = false
        for root in cat.roots where fm.fileExists(atPath: root.path) {
            let targets: [URL]
            if cat.listChildren {
                guard let kids = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                             options: [.skipsHiddenFiles]) else { denied = true; continue }
                targets = kids
            } else {
                targets = [root]
            }
            for u in targets {
                let (size, ok) = sizeOf(u)
                if !ok { denied = true }
                let opened = (try? u.resourceValues(forKeys: [.contentAccessDateKey]))?.contentAccessDate
                items.append(StorageItem(url: u, name: u.lastPathComponent, bytes: size, lastOpened: opened))
            }
        }
        items.sort { $0.bytes > $1.bytes }
        let total = items.reduce(0) { $0 + $1.bytes }
        let err = denied ? "Some files are hidden by macOS. Turn on Full Disk Access for StorageDock in System Settings → Privacy & Security to see them." : nil
        return (Array(items.prefix(60)), total, err)
    }

    /// Allocated size of a file or folder. `ok` is false when part of it couldn't be read.
    nonisolated static func sizeOf(_ url: URL) -> (Int64, Bool) {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        if let v = try? url.resourceValues(forKeys: Set(keys)), v.isDirectory != true {
            return (Int64(v.totalFileAllocatedSize ?? 0), true)
        }
        var ok = true
        var total: Int64 = 0
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [],
                                               errorHandler: { _, _ in ok = false; return true })
        while let f = e?.nextObject() as? URL {
            if let s = try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize {
                total += Int64(s)
            }
        }
        return (total, ok)
    }

    /// Whole libraries stay put: a photo library, or a category's own folder (all Messages attachments).
    nonisolated static func isProtected(_ url: URL, roots: [URL]) -> Bool {
        let libraries = ["photoslibrary", "photolibrary", "migratedphotolibrary", "aplibrary"]
        if libraries.contains(url.pathExtension.lowercased()) { return true }
        return roots.contains { $0.standardizedFileURL.path == url.standardizedFileURL.path }
    }

    func isProtected(_ item: StorageItem) -> Bool {
        Self.isProtected(item.url, roots: categories.flatMap(\.roots))
    }

    /// Moves the items to the Trash (recoverable). Returns where each one went, and names that failed.
    func moveToTrash(_ items: [StorageItem], in id: String) -> (moved: [(original: URL, trashed: URL)], failed: [String]) {
        var moved: [(URL, URL)] = []
        var failed: [String] = []
        for it in items {
            if isProtected(it) { failed.append(it.name); continue }
            var out: NSURL?
            do {
                try FileManager.default.trashItem(at: it.url, resultingItemURL: &out)
                if let t = out as URL? { moved.append((it.url, t)) }
            } catch { failed.append(it.name) }
        }
        refreshVolume()
        scan(id)
        return (moved.map { (original: $0.0, trashed: $0.1) }, failed)
    }

    /// Puts trashed items back where they were. Returns the names that couldn't be put back.
    func restore(_ moved: [(original: URL, trashed: URL)], in id: String) -> [String] {
        var failed: [String] = []
        for m in moved {
            do { try FileManager.default.moveItem(at: m.trashed, to: m.original) }
            catch { failed.append(m.original.lastPathComponent) }
        }
        refreshVolume()
        scan(id)
        return failed
    }
}

extension Int64 {
    var storageString: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
