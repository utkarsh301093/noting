import Foundation
import os

/// When, and on which device, a library record was last written. Kept next to the record on disk
/// (not in the model) so a sync engine can tell "theirs is newer" apart from "both changed it".
struct SyncStamp: Codable, Equatable {
    var modifiedDate: Date
    var deviceId: String
}

/// A file under the data folder that changed since the last sync. A deletion is a tombstone:
/// it tells other devices the file is gone, rather than missing because they never received it.
struct PendingChange: Codable, Equatable {
    /// Path relative to the data folder, e.g. `Library/Documents/<id>.json` or `Drawings/<id>.drawing`.
    var path: String
    var isDeletion: Bool
    var date: Date
    var deviceId: String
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
        /// The files exist but can't be read right now, because the iPad is locked. Nothing was
        /// changed on disk; load again after it is unlocked.
        case locked
    }

    /// Thrown while reading when a file is there but protected. Never treat this as corruption.
    private struct FileLocked: Error {}

    private static let log = Logger(subsystem: "OkNoted", category: "Storage")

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

    /// Called for every recorded change, including repeat writes that coalesce into an existing entry.
    var onChange: ((PendingChange) -> Void)?

    /// A folder or document decoded from a synced record file.
    enum LibraryRecord {
        case folder(Folder)
        case document(NoteDocument)
    }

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
        do {
            try loadJournal()
            return try loadLibrary(hadLibrary: hadLibrary)
        } catch {
            pendingChanges = [:]
            writtenFolders = [:]
            writtenDocuments = [:]
            return .locked
        }
    }

    private func loadLibrary(hadLibrary: Bool) throws -> LoadResult {
        // The legacy file stays in place until migration has fully succeeded, so an interrupted
        // migration simply runs again on the next launch.
        if fileManager.fileExists(atPath: legacyURL.path) {
            if let legacy = try readData(at: legacyURL).flatMap({ try? JSONDecoder().decode(LegacyLibrary.self, from: $0) }) {
                return try migrate(legacy)
            }
            // Never silently drop a library we couldn't read — move it aside and start fresh.
            let backupURL = root.appendingPathComponent("library_v1.unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? fileManager.moveItem(at: legacyURL, to: backupURL)
            Self.log.error("Library metadata unreadable; moved to \(backupURL.lastPathComponent, privacy: .public)")
        }

        guard hadLibrary else { return .empty }
        writtenFolders = try readRecords(in: foldersURL)
        writtenDocuments = try readRecords(in: documentsURL)
        return .loaded(
            folders: writtenFolders.values.map(\.record).sorted { $0.createdDate < $1.createdDate },
            documents: writtenDocuments.values.map(\.record).sorted { $0.createdDate < $1.createdDate }
        )
    }

    private func migrate(_ legacy: LegacyLibrary) throws -> LoadResult {
        // Records left by an earlier, incomplete migration may have been edited since; keep those.
        writtenFolders = try readRecords(in: foldersURL)
        writtenDocuments = try readRecords(in: documentsURL)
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
            Self.log.error("Library migration incomplete; will retry on next launch")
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

    private func readRecords<Record: Codable & Identifiable>(in directory: URL) throws -> [UUID: StoredRecord<Record>] where Record.ID == UUID {
        var result: [UUID: StoredRecord<Record>] = [:]
        let files = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "json" {
            guard let data = try readData(at: url),
                  let stored = try? JSONDecoder().decode(StoredRecord<Record>.self, from: data) else {
                quarantine(url)
                continue
            }
            result[stored.record.id] = stored
        }
        return result
    }

    /// The file's contents, or nil if it is missing or damaged. Throws `FileLocked` if it can't be
    /// read only because of data protection.
    private func readData(at url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoPermission {
            throw FileLocked()
        } catch {
            return nil
        }
    }

    /// Moves a file that can't be read out of the way, so it is never overwritten or deleted.
    func quarantine(_ url: URL) {
        let directory = libraryURL.appendingPathComponent("Unreadable", isDirectory: true)
        let name = "\(url.deletingPathExtension().lastPathComponent)-\(Int(Date().timeIntervalSince1970)).\(url.pathExtension)"
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try fileManager.moveItem(at: url, to: directory.appendingPathComponent(name))
            Self.log.error("Unreadable file \(url.lastPathComponent, privacy: .public); moved to Library/Unreadable")
        } catch {
            Self.log.error("Couldn't set aside unreadable file \(url.lastPathComponent, privacy: .public): \(error)")
        }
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
            Self.log.error("Failed to save \(url.lastPathComponent, privacy: .public): \(error)")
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
    /// same file (one per stroke) coalesce into one entry; only the in-memory date moves on, so the
    /// journal file isn't rewritten per stroke.
    func noteChange(at url: URL, deleted: Bool) {
        // Every URL here is built from `root`, so compare raw paths. (Standardizing would drop the
        // `/private` prefix only for files that still exist, breaking the match for deletions.)
        let rootPath = root.path + "/"
        let fullPath = url.path
        guard fullPath.hasPrefix(rootPath) else { return }
        let path = String(fullPath.dropFirst(rootPath.count))

        let isNew = pendingChanges[path]?.isDeletion != deleted
        let change = PendingChange(path: path, isDeletion: deleted, date: Date(), deviceId: Self.deviceId)
        pendingChanges[path] = change
        if isNew { saveJournal() }
        onChange?(change)
    }

    /// Marks a change as synced, unless the file changed again after `date` (when it was read for
    /// upload), or — with `onlyIfDeletion` — if the file was re-created after being deleted.
    func clearPendingChange(_ path: String, unlessChangedAfter date: Date? = nil, onlyIfDeletion: Bool = false) {
        guard let change = pendingChanges[path] else { return }
        if let date = date, change.date > date { return }
        if onlyIfDeletion && !change.isDeletion { return }
        pendingChanges[path] = nil
        saveJournal()
    }

    // MARK: - Sync support

    /// The synced folders: library records, drawings and PDFs.
    static let syncedDirectories = ["Library/Folders", "Library/Documents", "Drawings", "PDFs"]

    /// Resolves a synced path (e.g. from another device) to a file URL, or nil if it isn't one of
    /// the synced folders. Only the file name is taken from the path.
    func url(forSyncedPath path: String) -> URL? {
        let directory = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        guard Self.syncedDirectories.contains(directory), !name.isEmpty, !name.hasPrefix(".") else { return nil }
        return root.appendingPathComponent(directory, isDirectory: true).appendingPathComponent(name)
    }

    /// Every file sync mirrors, as relative paths.
    func allSyncedPaths() -> [String] {
        Self.syncedDirectories.flatMap { directory in
            let names = (try? fileManager.contentsOfDirectory(atPath: root.appendingPathComponent(directory).path)) ?? []
            return names.filter { !$0.hasPrefix(".") }.map { "\(directory)/\($0)" }
        }
    }

    /// The sync stamp of a folder or document record as last written here.
    func localStamp(forPath path: String) -> SyncStamp? {
        guard let (isFolder, id) = recordKey(path) else { return nil }
        return isFolder ? writtenFolders[id]?.stamp : writtenDocuments[id]?.stamp
    }

    func decodeRecord(path: String, data: Data) -> (record: LibraryRecord, stamp: SyncStamp)? {
        guard let (isFolder, _) = recordKey(path) else { return nil }
        let decoder = JSONDecoder()
        if isFolder {
            guard let stored = try? decoder.decode(StoredRecord<Folder>.self, from: data) else { return nil }
            return (.folder(stored.record), stored.stamp)
        }
        guard let stored = try? decoder.decode(StoredRecord<NoteDocument>.self, from: data) else { return nil }
        return (.document(stored.record), stored.stamp)
    }

    /// Writes a record file received from another device. It isn't recorded as a local change.
    func applyRemoteRecord(path: String, data: Data) -> LibraryRecord? {
        guard let url = url(forSyncedPath: path),
              let (decoded, stamp) = decodeRecord(path: path, data: data) else { return nil }
        do {
            try data.write(to: url, options: Self.writeOptions)
        } catch {
            Self.log.error("Failed to apply synced \(path, privacy: .public): \(error)")
            return nil
        }
        switch decoded {
        case .folder(let folder): writtenFolders[folder.id] = StoredRecord(stamp: stamp, record: folder)
        case .document(let doc): writtenDocuments[doc.id] = StoredRecord(stamp: stamp, record: doc)
        }
        clearPendingChange(path)
        return decoded
    }

    /// Removes a record file deleted on another device. Returns the id of the removed record.
    func removeRemoteRecord(path: String) -> (isFolder: Bool, id: UUID)? {
        guard let url = url(forSyncedPath: path), let key = recordKey(path) else { return nil }
        try? fileManager.removeItem(at: url)
        if key.isFolder { writtenFolders[key.id] = nil } else { writtenDocuments[key.id] = nil }
        clearPendingChange(path)
        return key
    }

    private func recordKey(_ path: String) -> (isFolder: Bool, id: UUID)? {
        let directory = (path as NSString).deletingLastPathComponent
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        guard let id = UUID(uuidString: name) else { return nil }
        switch directory {
        case "Library/Folders": return (true, id)
        case "Library/Documents": return (false, id)
        default: return nil
        }
    }

    private func loadJournal() throws {
        guard let data = try readData(at: journalURL),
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
            Self.log.error("Failed to save pending changes: \(error)")
        }
    }
}
