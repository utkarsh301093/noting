import Foundation

/// When, and on which device, a library record was last written. Kept next to the record on disk
/// (not in the model) so a sync engine can tell "theirs is newer" apart from "both changed it".
public struct SyncStamp: Codable, Equatable {
    public var modifiedDate: Date
    public var deviceId: String
}

/// A file under the data folder that changed since the last sync. A deletion is a tombstone:
/// it tells other devices the file is gone, rather than missing because they never received it.
public struct PendingChange: Codable, Equatable {
    /// Path relative to the data folder, e.g. `Library/Documents/<id>.json` or `Drawings/<id>.drawing`.
    public var path: String
    public var isDeletion: Bool
    public var date: Date
    public var deviceId: String
}

/// On-disk layout of the library metadata. One JSON file per folder and per document, so that
/// devices editing different notebooks never rewrite the same file:
///
///     <root>/Library/Folders/<folderId>.json
///     <root>/Library/Documents/<documentId>.json   (document metadata and its pages)
///     <root>/Library/pending-changes.json          (files changed since the last sync)
///     <root>/Drawings/…, <root>/PDFs/…              (owned by DocumentStore)
///
/// Libraries saved before this layout (`library_v1.json`) are migrated on first load; the old
/// file is kept as `library_v1.migrated.json`.
final class LibraryStorage {
    /// Files are written with complete data protection: encrypted whenever the iPad is locked.
    static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtection]

    /// Identifies this install in sync stamps and pending changes.
    static let deviceId: String = {
        let key = "NotingDeviceID"
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()

    private struct StoredRecord<Record: Codable>: Codable {
        var stamp: SyncStamp
        var record: Record
    }

    private struct LegacyLibrary: Codable {
        var folders: [Folder]
        var documents: [NoteDocument]
    }

    enum LoadResult {
        case loaded(folders: [Folder], documents: [NoteDocument])
        /// Nothing on disk yet: the caller should create starter content.
        case empty
    }

    private let fileManager = FileManager.default
    private let root: URL
    private let libraryURL: URL
    private let foldersURL: URL
    private let documentsURL: URL
    private let journalURL: URL
    private let legacyURL: URL

    /// What is currently on disk, so `save` only rewrites records that changed.
    private var writtenFolders: [UUID: StoredRecord<Folder>] = [:]
    private var writtenDocuments: [UUID: StoredRecord<NoteDocument>] = [:]

    /// Files changed since the last sync, keyed by relative path.
    private(set) var pendingChanges: [String: PendingChange] = [:]

    init(root: URL) {
        self.root = root
        self.libraryURL = root.appendingPathComponent("Library", isDirectory: true)
        self.foldersURL = libraryURL.appendingPathComponent("Folders", isDirectory: true)
        self.documentsURL = libraryURL.appendingPathComponent("Documents", isDirectory: true)
        self.journalURL = libraryURL.appendingPathComponent("pending-changes.json")
        self.legacyURL = root.appendingPathComponent("library_v1.json")
    }

    // MARK: - Loading

    func load() -> LoadResult {
        let hadLibrary = fileManager.fileExists(atPath: libraryURL.path)
        for dir in [libraryURL, foldersURL, documentsURL] {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            try? fileManager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: dir.path)
        }
        loadJournal()

        // The legacy file stays in place until migration has fully succeeded, so an interrupted
        // migration simply runs again on the next launch.
        if fileManager.fileExists(atPath: legacyURL.path) {
            if let legacy = (try? Data(contentsOf: legacyURL)).flatMap({ try? JSONDecoder().decode(LegacyLibrary.self, from: $0) }) {
                return migrate(legacy)
            }
            // Never silently drop a library we couldn't read — move it aside and start fresh.
            let backupURL = root.appendingPathComponent("library_v1.unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? fileManager.moveItem(at: legacyURL, to: backupURL)
            print("Library metadata unreadable; moved to \(backupURL.lastPathComponent)")
        }

        guard hadLibrary else { return .empty }
        writtenFolders = readRecords(in: foldersURL)
        writtenDocuments = readRecords(in: documentsURL)
        return .loaded(
            folders: writtenFolders.values.map(\.record).sorted { $0.createdDate < $1.createdDate },
            documents: writtenDocuments.values.map(\.record).sorted { $0.createdDate < $1.createdDate }
        )
    }

    private func migrate(_ legacy: LegacyLibrary) -> LoadResult {
        // Records left by an earlier, incomplete migration may have been edited since; keep those.
        writtenFolders = readRecords(in: foldersURL)
        writtenDocuments = readRecords(in: documentsURL)
        for folder in legacy.folders where writtenFolders[folder.id] == nil {
            let stored = StoredRecord(stamp: stamp(at: folder.updatedDate), record: folder)
            if write(stored, to: recordURL(folder.id, in: foldersURL)) { writtenFolders[folder.id] = stored }
        }
        for doc in legacy.documents where writtenDocuments[doc.id] == nil {
            let stored = StoredRecord(stamp: stamp(at: doc.updatedDate), record: doc)
            if write(stored, to: recordURL(doc.id, in: documentsURL)) { writtenDocuments[doc.id] = stored }
        }

        let complete = legacy.folders.allSatisfy { writtenFolders[$0.id] != nil }
            && legacy.documents.allSatisfy { writtenDocuments[$0.id] != nil }
        if complete {
            var migratedURL = root.appendingPathComponent("library_v1.migrated.json")
            if fileManager.fileExists(atPath: migratedURL.path) {
                migratedURL = root.appendingPathComponent("library_v1.migrated-\(Int(Date().timeIntervalSince1970)).json")
            }
            try? fileManager.moveItem(at: legacyURL, to: migratedURL)
        } else {
            print("Library migration incomplete; will retry on next launch")
        }
        // Unwritten legacy records stay in memory and are retried by the next `save`.
        var folders = writtenFolders.values.map(\.record)
        folders += legacy.folders.filter { writtenFolders[$0.id] == nil }
        var documents = writtenDocuments.values.map(\.record)
        documents += legacy.documents.filter { writtenDocuments[$0.id] == nil }
        return .loaded(
            folders: folders.sorted { $0.createdDate < $1.createdDate },
            documents: documents.sorted { $0.createdDate < $1.createdDate }
        )
    }

    private func readRecords<Record: Codable & Identifiable>(in directory: URL) -> [UUID: StoredRecord<Record>] where Record.ID == UUID {
        var result: [UUID: StoredRecord<Record>] = [:]
        let files = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let stored = try? JSONDecoder().decode(StoredRecord<Record>.self, from: data) else {
                // Keep unreadable records out of the way instead of deleting them.
                let quarantine = libraryURL.appendingPathComponent("Unreadable", isDirectory: true)
                try? fileManager.createDirectory(at: quarantine, withIntermediateDirectories: true)
                try? fileManager.moveItem(at: url, to: quarantine.appendingPathComponent(
                    "\(url.deletingPathExtension().lastPathComponent)-\(Int(Date().timeIntervalSince1970)).json"))
                print("Unreadable library record \(url.lastPathComponent); moved to Library/Unreadable")
                continue
            }
            result[stored.record.id] = stored
        }
        return result
    }

    // MARK: - Saving

    /// Writes every folder and document that changed since the last save, and deletes the files
    /// of records that are gone. Each changed record gets a fresh sync stamp.
    func save(folders: [Folder], documents: [NoteDocument]) {
        save(folders, into: &writtenFolders, directory: foldersURL)
        save(documents, into: &writtenDocuments, directory: documentsURL)
    }

    private func save<Record: Codable & Equatable & Identifiable>(
        _ records: [Record],
        into written: inout [UUID: StoredRecord<Record>],
        directory: URL
    ) where Record.ID == UUID {
        var liveIds: Set<UUID> = []
        for record in records {
            liveIds.insert(record.id)
            guard written[record.id]?.record != record else { continue }
            let stored = StoredRecord(stamp: stamp(at: Date()), record: record)
            let url = recordURL(record.id, in: directory)
            // On failure the snapshot is left alone, so the next save retries the write.
            if write(stored, to: url) {
                written[record.id] = stored
                noteChange(at: url, deleted: false)
            }
        }
        for id in written.keys where !liveIds.contains(id) {
            let url = recordURL(id, in: directory)
            try? fileManager.removeItem(at: url)
            written[id] = nil
            noteChange(at: url, deleted: true)
        }
    }

    private func write<Record: Codable>(_ stored: StoredRecord<Record>, to url: URL) -> Bool {
        do {
            try JSONEncoder().encode(stored).write(to: url, options: Self.writeOptions)
            return true
        } catch {
            print("Failed to save \(url.lastPathComponent): \(error)")
            return false
        }
    }

    private func recordURL(_ id: UUID, in directory: URL) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }

    private func stamp(at date: Date) -> SyncStamp {
        SyncStamp(modifiedDate: date, deviceId: Self.deviceId)
    }

    // MARK: - Pending changes

    /// Records that a file under the data folder was written or deleted. Repeated writes to the
    /// same file (one per stroke) coalesce into one entry without touching the journal again.
    func noteChange(at url: URL, deleted: Bool) {
        // Every URL here is built from `root`, so compare raw paths. (Standardizing would drop the
        // `/private` prefix only for files that still exist, breaking the match for deletions.)
        let rootPath = root.path + "/"
        let fullPath = url.path
        guard fullPath.hasPrefix(rootPath) else { return }
        let path = String(fullPath.dropFirst(rootPath.count))

        if pendingChanges[path]?.isDeletion == deleted { return }
        pendingChanges[path] = PendingChange(path: path, isDeletion: deleted, date: Date(), deviceId: Self.deviceId)
        saveJournal()
    }

    private func loadJournal() {
        guard let data = try? Data(contentsOf: journalURL),
              let changes = try? JSONDecoder().decode([PendingChange].self, from: data) else { return }
        for change in changes {
            pendingChanges[change.path] = change
        }
    }

    private func saveJournal() {
        let changes = pendingChanges.values.sorted { $0.path < $1.path }
        do {
            try JSONEncoder().encode(changes).write(to: journalURL, options: Self.writeOptions)
        } catch {
            print("Failed to save pending changes: \(error)")
        }
    }
}
