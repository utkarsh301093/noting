import XCTest
@testable import NotingCore

final class LibraryStorageTests: XCTestCase {
    private var root: URL!
    private let fileManager = FileManager.default

    override func setUpWithError() throws {
        root = fileManager.temporaryDirectory.appendingPathComponent("NotingTests-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try fileManager.removeItem(at: root)
    }

    // MARK: Loading and saving

    func testNewLibraryIsEmpty() {
        guard case .empty = LibraryStorage(root: root).load() else { return XCTFail("Expected an empty library") }
    }

    func testSavedLibraryLoadsBack() throws {
        let (folder, document) = makeLibrary()
        try save(folders: [folder], documents: [document])

        let loaded = try load()
        XCTAssertEqual(loaded.folders, [folder])
        XCTAssertEqual(loaded.documents, [document])
    }

    func testOnlyChangedRecordsAreRewritten() throws {
        let (folder, document) = makeLibrary()
        let storage = LibraryStorage(root: root)
        _ = storage.load()
        storage.save(folders: [folder], documents: [document])

        var changes: [String] = []
        storage.onChange = { changes.append($0.path) }
        var renamed = document
        renamed.title = "Renamed"
        storage.save(folders: [folder], documents: [renamed])
        XCTAssertEqual(changes, [path(of: document)])
    }

    func testRemovedRecordLeavesATombstone() throws {
        let (folder, document) = makeLibrary()
        let storage = LibraryStorage(root: root)
        _ = storage.load()
        storage.save(folders: [folder], documents: [document])
        storage.save(folders: [folder], documents: [])

        XCTAssertFalse(fileManager.fileExists(atPath: url(of: document).path))
        XCTAssertEqual(storage.pendingChanges[path(of: document)]?.isDeletion, true)

        let reopened = LibraryStorage(root: root)
        _ = reopened.load()
        XCTAssertEqual(reopened.pendingChanges[path(of: document)]?.isDeletion, true, "Pending changes survive a restart")
    }

    // MARK: Never losing data

    func testLockedLibraryIsLeftUntouched() throws {
        let (folder, document) = makeLibrary()
        try save(folders: [folder], documents: [document])

        // Data protection makes files unreadable while the iPad is locked; so do missing permissions.
        let file = url(of: document).path
        try fileManager.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file)
        let storage = LibraryStorage(root: root)
        guard case .locked = storage.load() else { return XCTFail("Expected a locked library") }
        XCTAssertTrue(fileManager.fileExists(atPath: file), "A locked record must not be moved aside")

        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        guard case let .loaded(folders, documents) = storage.load() else { return XCTFail("Expected a library") }
        XCTAssertEqual(folders, [folder])
        XCTAssertEqual(documents, [document])
    }

    func testDamagedRecordIsSetAsideNotDeleted() throws {
        let (folder, document) = makeLibrary()
        try save(folders: [folder], documents: [document])
        let damaged = Data("not json".utf8)
        try damaged.write(to: url(of: document))

        let loaded = try load()
        XCTAssertEqual(loaded.folders, [folder])
        XCTAssertTrue(loaded.documents.isEmpty)

        let quarantine = root.appendingPathComponent("Library/Unreadable")
        let files = try fileManager.contentsOfDirectory(at: quarantine, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(try Data(contentsOf: files[0]), damaged)
    }

    func testOldSingleFileLibraryIsMigrated() throws {
        struct OldLibrary: Encodable {
            let folders: [Folder]
            let documents: [NoteDocument]
        }
        let (folder, document) = makeLibrary()
        let old = root.appendingPathComponent("library_v1.json")
        try JSONEncoder().encode(OldLibrary(folders: [folder], documents: [document])).write(to: old)

        let loaded = try load()
        XCTAssertEqual(loaded.folders, [folder])
        XCTAssertEqual(loaded.documents, [document])
        XCTAssertFalse(fileManager.fileExists(atPath: old.path))
        XCTAssertTrue(fileManager.fileExists(atPath: root.appendingPathComponent("library_v1.migrated.json").path))
        XCTAssertTrue(fileManager.fileExists(atPath: url(of: document).path))
    }

    // MARK: Sync support

    func testSyncedPathsCannotEscapeTheLibrary() {
        let storage = LibraryStorage(root: root)
        XCTAssertNotNil(storage.url(forSyncedPath: "Drawings/a.drawing"))
        for path in ["../secret", "Drawings/../../secret", "Drawings/..", "Drawings/.hidden", "Library/pending-changes.json", "/etc/passwd", ""] {
            XCTAssertNil(storage.url(forSyncedPath: path), path)
        }
    }

    func testChangeMadeDuringUploadStaysPending() {
        let storage = LibraryStorage(root: root)
        _ = storage.load()
        let file = root.appendingPathComponent("Drawings/a.drawing")
        let uploadStarted = Date(timeIntervalSinceNow: -1)
        storage.noteChange(at: file, deleted: false)

        storage.clearPendingChange("Drawings/a.drawing", unlessChangedAfter: uploadStarted)
        XCTAssertNotNil(storage.pendingChanges["Drawings/a.drawing"])
        storage.clearPendingChange("Drawings/a.drawing", unlessChangedAfter: Date())
        XCTAssertNil(storage.pendingChanges["Drawings/a.drawing"])
    }

    // MARK: Helpers

    private func makeLibrary() -> (Folder, NoteDocument) {
        let folder = Folder(name: "Biology")
        var document = NoteDocument(title: "Cells", folderId: folder.id)
        document.pages = [NotePage(documentId: document.id, pageIndex: 0)]
        return (folder, document)
    }

    private func save(folders: [Folder], documents: [NoteDocument]) throws {
        let storage = LibraryStorage(root: root)
        _ = storage.load()
        storage.save(folders: folders, documents: documents)
    }

    private func load() throws -> (folders: [Folder], documents: [NoteDocument]) {
        guard case let .loaded(folders, documents) = LibraryStorage(root: root).load() else {
            struct LoadFailed: Error {}
            throw LoadFailed()
        }
        return (folders, documents)
    }

    private func path(of document: NoteDocument) -> String { "Library/Documents/\(document.id.uuidString).json" }
    private func url(of document: NoteDocument) -> URL { root.appendingPathComponent(path(of: document)) }
}
