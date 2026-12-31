import XCTest
@testable import StorageDock

final class StorageModelTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("big/inner"), withIntermediateDirectories: true)
        try Data(count: 400_000).write(to: folder.appendingPathComponent("big/inner/a.bin"))
        try Data(count: 20_000).write(to: folder.appendingPathComponent("small.bin"))
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func category(listChildren: Bool) -> StorageCategory {
        StorageCategory(id: "t", name: "T", symbol: "doc", color: .red, roots: [folder], listChildren: listChildren)
    }

    func testListsLargestFirstAndCountsNestedFiles() {
        let (items, total, error) = StorageModel.measure(category(listChildren: true))
        XCTAssertEqual(items.map(\.name), ["big", "small.bin"])
        XCTAssertGreaterThanOrEqual(items[0].bytes, 400_000)
        XCTAssertEqual(total, items.reduce(0) { $0 + $1.bytes })
        XCTAssertNil(error)
    }

    func testSingleRowCategoryMeasuresTheWholeFolder() {
        let (items, total, _) = StorageModel.measure(category(listChildren: false))
        XCTAssertEqual(items.count, 1)
        XCTAssertGreaterThanOrEqual(total, 420_000)
    }

    func testMissingFolderIsEmptyNotAnError() {
        var c = category(listChildren: true)
        c = StorageCategory(id: c.id, name: c.name, symbol: c.symbol, color: c.color,
                            roots: [folder.appendingPathComponent("nope")], listChildren: true)
        let (items, total, error) = StorageModel.measure(c)
        XCTAssertTrue(items.isEmpty)
        XCTAssertEqual(total, 0)
        XCTAssertNil(error)
    }

    @MainActor
    func testWholeLibrariesAreNeverMovedToTheTrash() throws {
        let model = StorageModel(sample: true)
        let library = folder.appendingPathComponent("Photos Library.PhotosLibrary")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        let item = StorageItem(url: library, name: "Photos Library", bytes: 1, lastOpened: nil)
        let result = model.moveToTrash([item], in: "none")
        XCTAssertTrue(result.moved.isEmpty)
        XCTAssertEqual(result.failed, ["Photos Library"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.path))
    }

    @MainActor
    func testCategoryFoldersAreProtectedButOrdinaryItemsAreNot() throws {
        let messages = try XCTUnwrap(StorageModel(sample: true).categories.first { $0.id == "messages" }?.roots.first)
        XCTAssertTrue(StorageModel.isProtected(messages, roots: [messages]))
        XCTAssertTrue(StorageModel.isProtected(URL(fileURLWithPath: messages.path + "/"), roots: [messages]))
        XCTAssertFalse(StorageModel.isProtected(folder.appendingPathComponent("small.bin"), roots: [messages]))
    }

    @MainActor
    func testRestorePutsFilesBackAndNamesTheOnesItCannot() throws {
        let model = StorageModel(sample: true)
        let trashed = folder.appendingPathComponent("small.bin"), original = folder.appendingPathComponent("back.bin")
        let failed = model.restore([(original: original, trashed: trashed),
                                    (original: folder.appendingPathComponent("lost.txt"), trashed: folder.appendingPathComponent("gone"))],
                                   in: "none")
        XCTAssertEqual(failed, ["lost.txt"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
    }
}
