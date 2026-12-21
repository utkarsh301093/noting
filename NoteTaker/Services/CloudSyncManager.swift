import Foundation
import CloudKit
import PencilKit
import UIKit

/// Where the library is synced. Only iCloud is implemented so far.
public enum SyncProvider: String, CaseIterable, Identifiable {
    case off
    case iCloud
    case googleDrive

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Off"
        case .iCloud: return "iCloud"
        case .googleDrive: return "Google Drive"
        }
    }

    public var isAvailable: Bool { self != .googleDrive }
}

/// How often the library syncs. Only Instant syncs in the background (iCloud push); the timed
/// modes run while Noting is open, plus whenever it is opened.
public enum SyncFrequency: String, CaseIterable, Identifiable {
    case instant
    case every5Minutes
    case every15Minutes
    case hourly
    case manual

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .instant: return "Instant"
        case .every5Minutes: return "Every 5 Minutes"
        case .every15Minutes: return "Every 15 Minutes"
        case .hourly: return "Every Hour"
        case .manual: return "Manually"
        }
    }

    var interval: TimeInterval? {
        switch self {
        case .every5Minutes: return 5 * 60
        case .every15Minutes: return 15 * 60
        case .hourly: return 60 * 60
        case .instant, .manual: return nil
        }
    }
}

/// Syncs the library through the user's private iCloud database with `CKSyncEngine`.
///
/// Every synced file (folder and document records, page drawings, PDFs — see
/// `LibraryStorage.syncedDirectories`) is one `LibraryFile` record named after its path. Library
/// records travel in encrypted fields, drawings and PDFs as assets. Local edits reach the engine
/// through the pending-changes journal, which also survives restarts and locked-device failures.
///
/// Conflicts (a file changed here and on another device before either synced):
/// - folders: the newer change wins;
/// - documents: the newer version wins, but pages that only the other version has are kept;
/// - drawings: strokes from both versions are combined, so no ink is lost.
@MainActor
public final class CloudSyncManager: ObservableObject {
    public static let shared = CloudSyncManager()

    public enum Status: Equatable {
        case off
        /// This build has no iCloud container configured.
        case notConfigured
        case needsAccount(String)
        case syncing
        case idle
        case error(String)
    }

    @Published public var provider: SyncProvider {
        didSet {
            guard provider != oldValue else { return }
            UserDefaults.standard.set(provider.rawValue, forKey: Keys.provider)
            restart()
        }
    }

    @Published public var frequency: SyncFrequency {
        didSet {
            guard frequency != oldValue else { return }
            UserDefaults.standard.set(frequency.rawValue, forKey: Keys.frequency)
            restart()
        }
    }

    @Published public private(set) var status: Status = .off
    @Published public private(set) var lastSyncDate: Date?
    @Published public private(set) var pendingCount = 0
    /// Something the user should know that isn't an error, e.g. sync was turned off because the
    /// iCloud account changed.
    @Published public var notice: String?

    /// The CloudKit container from the build settings (`NOTING_ICLOUD_CONTAINER`); nil if not set.
    public static let containerIdentifier: String? = {
        let value = Bundle.main.object(forInfoDictionaryKey: "NotingCloudKitContainer") as? String
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty, !value.hasPrefix("$(") else { return nil }
        return value
    }()

    public var isICloudConfigured: Bool { Self.containerIdentifier != nil }

    private enum Keys {
        static let provider = "NotingSyncProvider"
        static let frequency = "NotingSyncFrequency"
        static let lastSync = "NotingSyncLastDate"
        static let initialSyncDone = "NotingSyncInitialSyncDone"
    }

    private static let zoneID = CKRecordZone.ID(zoneName: "NotingLibrary")
    private static let recordType = "LibraryFile"

    private let store = DocumentStore.shared
    private let fileManager = FileManager.default
    private var engine: CKSyncEngine?
    private var timer: Timer?
    /// Bumped on every start/stop, so a slow start that was superseded doesn't install its engine.
    private var generation = 0
    /// When each path was last read for upload; a change after that keeps it pending.
    private var uploadReadDates: [String: Date] = [:]
    private var fetchedRecordCount = 0

    /// Sync bookkeeping lives outside the user-visible data folder. Protected until first unlock,
    /// so pushes that arrive while the iPad is locked can still be recorded.
    private let syncDirectoryURL: URL
    private var stateURL: URL { syncDirectoryURL.appendingPathComponent("engine-state.json") }
    private var systemFieldsURL: URL { syncDirectoryURL.appendingPathComponent("Records", isDirectory: true) }
    private var inboxURL: URL { syncDirectoryURL.appendingPathComponent("Inbox", isDirectory: true) }
    private var uploadStagingURL: URL { fileManager.temporaryDirectory.appendingPathComponent("NotingSyncUploads", isDirectory: true) }

    private var isInitialSyncDone: Bool {
        get { UserDefaults.standard.bool(forKey: Keys.initialSyncDone) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.initialSyncDone) }
    }

    private init() {
        let defaults = UserDefaults.standard
        provider = defaults.string(forKey: Keys.provider).flatMap(SyncProvider.init(rawValue:)) ?? .off
        frequency = defaults.string(forKey: Keys.frequency).flatMap(SyncFrequency.init(rawValue:)) ?? .instant
        lastSyncDate = defaults.object(forKey: Keys.lastSync) as? Date
        syncDirectoryURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotingSync", isDirectory: true)

        for dir in [syncDirectoryURL, systemFieldsURL, inboxURL] {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            try? fileManager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dir.path)
        }

        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.catchUpAfterUnlock() }
        }
    }

    // MARK: - Lifecycle

    /// Starts syncing if the user turned it on. Call once at launch.
    public func start() {
        restart()
    }

    /// Call when the app comes to the foreground.
    public func appDidBecomeActive() {
        guard engine != nil else { return }
        guard isInitialSyncDone else {
            if case .error = status { restart() } // the first sync failed earlier; try it again
            return
        }
        catchUpAfterUnlock()
        if frequency != .manual {
            Task { await syncNow() }
        }
    }

    private func restart() {
        stop()
        guard provider == .iCloud else {
            status = .off
            return
        }
        guard let containerId = Self.containerIdentifier else {
            status = .notConfigured
            return
        }
        generation += 1
        let startGeneration = generation
        status = .syncing
        Task { await startICloud(containerId: containerId, generation: startGeneration) }
    }

    private func stop() {
        generation += 1
        engine = nil
        timer?.invalidate()
        timer = nil
        store.storage.onChange = nil
    }

    private func startICloud(containerId: String, generation startGeneration: Int) async {
        let container = CKContainer(identifier: containerId)
        let accountStatus: CKAccountStatus
        do {
            accountStatus = try await container.accountStatus()
        } catch {
            guard startGeneration == generation else { return }
            status = .error(Self.describe(error))
            return
        }
        guard startGeneration == generation else { return }
        guard accountStatus == .available else {
            status = .needsAccount(Self.describe(accountStatus))
            return
        }

        var configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: loadState(),
            delegate: self
        )
        configuration.automaticallySync = frequency == .instant
        let engine = CKSyncEngine(configuration)
        self.engine = engine

        store.storage.onChange = { [weak self] change in
            self?.changeRecorded(change)
        }
        processInbox()

        if isInitialSyncDone {
            requeueJournal()
        } else {
            guard await initialSync(engine) else { return }
        }
        guard startGeneration == generation else { return }

        if let interval = frequency.interval {
            timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { Task { await self?.syncNow() } }
            }
        }
        if frequency != .manual {
            await syncNow()
        } else {
            status = .idle
        }
    }

    /// First sync with this iCloud account: download what's there, then queue everything local for
    /// upload. Returns false if it failed (it runs again on the next start).
    private func initialSync(_ engine: CKSyncEngine) async -> Bool {
        status = .syncing
        let starter = store.untouchedStarterContent()
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
        fetchedRecordCount = 0
        do {
            try await engine.fetchChanges()
        } catch {
            if engine === self.engine { status = .error(Self.describe(error)) }
            return false
        }
        guard engine === self.engine else { return false }

        // Joining an existing library: drop the empty first-launch notebook instead of uploading it.
        if fetchedRecordCount > 0, let starter = starter {
            store.removeStarterContent(folderId: starter.folderId, documentId: starter.documentId)
        }

        let saves = store.storage.allSyncedPaths().map { CKSyncEngine.PendingRecordZoneChange.saveRecord(recordID(for: $0)) }
        let deletions = store.storage.pendingChanges.values.filter(\.isDeletion).map { CKSyncEngine.PendingRecordZoneChange.deleteRecord(recordID(for: $0.path)) }
        engine.state.add(pendingRecordZoneChanges: saves + deletions)
        isInitialSyncDone = true
        updatePendingCount()
        return true
    }

    /// Fetches and sends now, regardless of the frequency setting.
    public func syncNow() async {
        guard let engine = engine else { return }
        status = .syncing
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            guard engine === self.engine else { return }
            markSynced()
        } catch {
            guard engine === self.engine else { return }
            status = .error(Self.describe(error))
        }
    }

    private func markSynced() {
        lastSyncDate = Date()
        UserDefaults.standard.set(lastSyncDate, forKey: Keys.lastSync)
        updatePendingCount()
        if case .error = status, pendingCount > 0 { return }
        status = .idle
    }

    private func updatePendingCount() {
        pendingCount = store.storage.pendingChanges.count
    }

    // MARK: - Local changes

    private func changeRecorded(_ change: PendingChange) {
        guard isInitialSyncDone else { return }
        pend(change)
        if pendingCount != store.storage.pendingChanges.count { updatePendingCount() }
    }

    private func pend(_ change: PendingChange) {
        let id = recordID(for: change.path)
        engine?.state.add(pendingRecordZoneChanges: [change.isDeletion ? .deleteRecord(id) : .saveRecord(id)])
    }

    /// Hands every journaled change to the engine again (it drops changes it couldn't send while
    /// the iPad was locked, and the journal outlives app restarts).
    private func requeueJournal() {
        for change in store.storage.pendingChanges.values {
            pend(change)
        }
        updatePendingCount()
    }

    private func catchUpAfterUnlock() {
        guard engine != nil, isInitialSyncDone else { return }
        processInbox()
        requeueJournal()
    }

    // MARK: - Records

    private func recordID(for path: String) -> CKRecord.ID {
        CKRecord.ID(recordName: path.replacingOccurrences(of: "/", with: ":"), zoneID: Self.zoneID)
    }

    private func path(for recordID: CKRecord.ID) -> String? {
        guard recordID.zoneID == Self.zoneID else { return nil }
        let path = recordID.recordName.replacingOccurrences(of: ":", with: "/")
        return store.storage.url(forSyncedPath: path) == nil ? nil : path
    }

    private func makeRecord(for recordID: CKRecord.ID) -> CKRecord? {
        guard let path = path(for: recordID) else { return nil }
        // Files are encrypted while the iPad is locked; the journal keeps the change for later.
        guard UIApplication.shared.isProtectedDataAvailable,
              let url = store.storage.url(forSyncedPath: path) else { return nil }
        let readDate = Date()
        guard let data = try? Data(contentsOf: url) else {
            store.storage.clearPendingChange(path, unlessChangedAfter: readDate) // file is gone; nothing to send
            return nil
        }

        let record = savedRecord(for: recordID) ?? CKRecord(recordType: Self.recordType, recordID: recordID)
        record["path"] = path as NSString
        record["deviceId"] = LibraryStorage.deviceId as NSString
        let modified = store.storage.localStamp(forPath: path)?.modifiedDate
            ?? store.storage.pendingChanges[path]?.date
            ?? (try? fileManager.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
            ?? readDate
        record["modifiedDate"] = modified as NSDate

        if path.hasPrefix("Library/") {
            record.encryptedValues["data"] = data as NSData
        } else {
            try? fileManager.createDirectory(at: uploadStagingURL, withIntermediateDirectories: true)
            let staged = uploadStagingURL.appendingPathComponent(UUID().uuidString)
            guard (try? data.write(to: staged, options: .completeFileProtectionUntilFirstUserAuthentication)) != nil else { return nil }
            record["asset"] = CKAsset(fileURL: staged)
        }
        uploadReadDates[path] = readDate
        return record
    }

    private static func fileData(of record: CKRecord) -> Data? {
        if let data = record.encryptedValues["data"] as? Data { return data }
        if let url = (record["asset"] as? CKAsset)?.fileURL { return try? Data(contentsOf: url) }
        return nil
    }

    // MARK: - Remote changes

    private func handleFetched(_ record: CKRecord) {
        guard let path = path(for: record.recordID) else { return }
        saveSystemFields(record)
        guard let data = Self.fileData(of: record) else { return }
        guard UIApplication.shared.isProtectedDataAvailable else {
            stashInInbox(path: path, data: data)
            return
        }
        applyIncoming(path: path, data: data)
    }

    private func handleFetchedDeletion(_ recordID: CKRecord.ID) {
        guard let path = path(for: recordID) else { return }
        removeSystemFields(for: recordID)
        guard UIApplication.shared.isProtectedDataAvailable else {
            stashInInbox(path: path, data: nil)
            return
        }
        applyIncomingDeletion(path: path)
    }

    private func applyIncoming(path: String, data: Data) {
        guard let url = store.storage.url(forSyncedPath: path) else { return }
        let localData = try? Data(contentsOf: url)
        if localData == data { return } // e.g. our own upload coming back

        switch store.storage.pendingChanges[path] {
        case .some(let change) where change.isDeletion:
            return // deleted here; our deletion is on its way
        case .some:
            resolveConflict(path: path, localData: localData, remoteData: data)
        case nil:
            store.applySyncedFile(path: path, data: data)
        }
    }

    private func applyIncomingDeletion(path: String) {
        if let change = store.storage.pendingChanges[path], !change.isDeletion {
            pend(change) // edited here since: keep it, and upload it again
            return
        }
        store.applySyncedDeletion(path: path)
    }

    /// The file changed here and on another device since the last sync.
    private func resolveConflict(path: String, localData: Data?, remoteData: Data) {
        guard let localData = localData else {
            store.applySyncedFile(path: path, data: remoteData)
            return
        }

        if path.hasPrefix("Drawings/") {
            guard let local = try? PKDrawing(data: localData), let remote = try? PKDrawing(data: remoteData) else {
                store.applySyncedFile(path: path, data: remoteData)
                return
            }
            let merged = Self.merge(local, remote)
            if merged.strokes.count == remote.strokes.count {
                store.applySyncedFile(path: path, data: remoteData)
            } else {
                store.saveMergedDrawing(merged, path: path)
            }
            return
        }

        guard let remote = store.storage.decodeRecord(path: path, data: remoteData),
              let localStamp = store.storage.localStamp(forPath: path) else {
            store.applySyncedFile(path: path, data: remoteData)
            return
        }
        let remoteIsNewer = remote.stamp.modifiedDate > localStamp.modifiedDate

        switch remote.record {
        case .folder:
            if remoteIsNewer {
                store.applySyncedFile(path: path, data: remoteData)
            } else if let change = store.storage.pendingChanges[path] {
                pend(change)
            }
        case .document(let remoteDoc):
            guard let localDoc = store.documents.first(where: { $0.id == remoteDoc.id }) else {
                store.applySyncedFile(path: path, data: remoteData)
                return
            }
            let merged = remoteIsNewer
                ? Self.merge(newer: remoteDoc, older: localDoc)
                : Self.merge(newer: localDoc, older: remoteDoc)
            store.applySyncedFile(path: path, data: remoteData)
            if merged != remoteDoc {
                store.saveMergedDocument(merged)
            }
        }
    }

    /// The newer document, plus any pages only the older one has (added on the other device),
    /// inserted after the page they followed there.
    static func merge(newer: NoteDocument, older: NoteDocument) -> NoteDocument {
        var result = newer
        let known = Set(newer.pages.map(\.id))
        for (index, page) in older.pages.enumerated() where !known.contains(page.id) {
            let previousId = index > 0 ? older.pages[index - 1].id : nil
            let insertAt = previousId.flatMap { id in result.pages.firstIndex { $0.id == id }.map { $0 + 1 } } ?? result.pages.count
            result.pages.insert(page, at: insertAt)
        }
        for i in result.pages.indices {
            result.pages[i].pageIndex = i
        }
        return result
    }

    /// All strokes of both drawings, without the ones they share.
    static func merge(_ a: PKDrawing, _ b: PKDrawing) -> PKDrawing {
        func key(_ stroke: PKStroke) -> String {
            let bounds = stroke.renderBounds
            return "\(stroke.path.creationDate.timeIntervalSinceReferenceDate)|\(stroke.path.count)|\(stroke.ink.inkType.rawValue)|\(bounds.origin.x),\(bounds.origin.y),\(bounds.width),\(bounds.height)"
        }
        var seen = Set(a.strokes.map(key))
        var strokes = a.strokes
        for stroke in b.strokes where seen.insert(key(stroke)).inserted {
            strokes.append(stroke)
        }
        return PKDrawing(strokes: strokes)
    }

    // MARK: - Sent changes

    private func handleSent(_ event: CKSyncEngine.Event.SentRecordZoneChanges) {
        for record in event.savedRecords {
            guard let path = path(for: record.recordID) else { continue }
            saveSystemFields(record)
            store.storage.clearPendingChange(path, unlessChangedAfter: uploadReadDates.removeValue(forKey: path) ?? .distantPast)
        }
        for recordID in event.deletedRecordIDs {
            guard let path = path(for: recordID) else { continue }
            removeSystemFields(for: recordID)
            store.storage.clearPendingChange(path, onlyIfDeletion: true)
        }
        for failure in event.failedRecordSaves {
            let recordID = failure.record.recordID
            guard let path = path(for: recordID) else { continue }
            uploadReadDates[path] = nil
            switch failure.error.code {
            case .serverRecordChanged:
                // Another device saved this file first: merge with its version, then send again.
                guard let serverRecord = failure.error.serverRecord else { continue }
                saveSystemFields(serverRecord)
                if let data = Self.fileData(of: serverRecord) {
                    let localData = store.storage.url(forSyncedPath: path).flatMap { try? Data(contentsOf: $0) }
                    resolveConflict(path: path, localData: localData, remoteData: data)
                }
            case .zoneNotFound:
                engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
                requeue(path)
            case .unknownItem:
                removeSystemFields(for: recordID) // deleted on the server; upload it as new
                requeue(path)
            case .quotaExceeded:
                status = .error("Your iCloud storage is full. Free up space or upgrade iCloud+ to keep syncing.")
                requeue(path)
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited, .notAuthenticated, .operationCancelled:
                break // the engine retries these itself
            default:
                status = .error(Self.describe(failure.error))
            }
        }
        for (recordID, error) in event.failedRecordDeletes {
            guard let path = path(for: recordID) else { continue }
            if error.code == .unknownItem {
                removeSystemFields(for: recordID)
                store.storage.clearPendingChange(path, onlyIfDeletion: true)
            }
        }
        updatePendingCount()
    }

    private func requeue(_ path: String) {
        if let change = store.storage.pendingChanges[path] {
            pend(change)
        } else {
            engine?.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(for: path))])
        }
    }

    // MARK: - Account & zone changes

    private func handleAccountChange(_ event: CKSyncEngine.Event.AccountChange) {
        switch event.changeType {
        case .signIn:
            break
        case .signOut:
            resetSyncState()
            notice = "You signed out of iCloud, so sync was turned off. Your notes are still on this iPad."
            provider = .off
        case .switchAccounts:
            resetSyncState()
            notice = "The iCloud account changed, so sync was turned off. Your notes are still on this iPad; turn sync on to use them with the new account."
            provider = .off
        @unknown default:
            break
        }
    }

    private func handleZoneDeleted(_ reason: CKDatabase.DatabaseChange.Deletion.Reason) {
        switch reason {
        case .encryptedDataReset:
            // The user reset their iCloud encryption keys: upload everything again.
            resetSyncState()
            restart()
        default:
            resetSyncState()
            notice = "Noting's data was removed from iCloud, so sync was turned off. Your notes are still on this iPad; turn sync on to upload them again."
            provider = .off
        }
    }

    /// Forgets everything about the iCloud side. Never touches the notes themselves.
    private func resetSyncState() {
        stop()
        try? fileManager.removeItem(at: stateURL)
        for dir in [systemFieldsURL, inboxURL] {
            try? fileManager.removeItem(at: dir)
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        isInitialSyncDone = false
        uploadReadDates = [:]
    }

    // MARK: - Persistence of sync bookkeeping

    private func loadState() -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    private func saveState(_ state: CKSyncEngine.State.Serialization) {
        do {
            try JSONEncoder().encode(state).write(to: stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            print("Failed to save sync state: \(error)")
        }
    }

    /// The last record the server returned for a file (its change tag), so the next save of that
    /// file isn't treated as a conflict.
    private func systemFieldsFile(for recordID: CKRecord.ID) -> URL {
        systemFieldsURL.appendingPathComponent(recordID.recordName)
    }

    private func saveSystemFields(_ record: CKRecord) {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        try? coder.encodedData.write(to: systemFieldsFile(for: record.recordID), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func savedRecord(for recordID: CKRecord.ID) -> CKRecord? {
        guard let data = try? Data(contentsOf: systemFieldsFile(for: recordID)),
              let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    private func removeSystemFields(for recordID: CKRecord.ID) {
        try? fileManager.removeItem(at: systemFieldsFile(for: recordID))
    }

    /// Changes fetched while the iPad was locked wait here (readable after first unlock) until the
    /// library files can be written again.
    private func stashInInbox(path: String, data: Data?) {
        let name = path.replacingOccurrences(of: "/", with: ":")
        let dataURL = inboxURL.appendingPathComponent(name + ".data")
        let deletedURL = inboxURL.appendingPathComponent(name + ".deleted")
        try? fileManager.removeItem(at: dataURL)
        try? fileManager.removeItem(at: deletedURL)
        try? (data ?? Data()).write(to: data == nil ? deletedURL : dataURL, options: .completeFileProtectionUntilFirstUserAuthentication)
    }

    private func processInbox() {
        guard UIApplication.shared.isProtectedDataAvailable,
              let names = try? fileManager.contentsOfDirectory(atPath: inboxURL.path) else { return }
        for name in names {
            let url = inboxURL.appendingPathComponent(name)
            let ext = (name as NSString).pathExtension
            let path = (name as NSString).deletingPathExtension.replacingOccurrences(of: ":", with: "/")
            if store.storage.url(forSyncedPath: path) != nil {
                if ext == "deleted" {
                    applyIncomingDeletion(path: path)
                } else if ext == "data", let data = try? Data(contentsOf: url) {
                    applyIncoming(path: path, data: data)
                }
            }
            try? fileManager.removeItem(at: url)
        }
    }

    // MARK: - Messages

    private static func describe(_ status: CKAccountStatus) -> String {
        switch status {
        case .noAccount: return "Sign in to iCloud in the Settings app to sync your notes."
        case .restricted: return "iCloud is restricted on this device (e.g. by Screen Time or device management)."
        case .temporarilyUnavailable: return "iCloud is temporarily unavailable. Check Settings › Apple Account."
        case .couldNotDetermine: return "Couldn't check your iCloud account. Try again later."
        default: return "iCloud isn't available."
        }
    }

    private static func describe(_ error: Error) -> String {
        guard let error = error as? CKError else { return error.localizedDescription }
        switch error.code {
        case .networkUnavailable, .networkFailure: return "You're offline. Noting will sync when you're back online."
        case .notAuthenticated: return "Sign in to iCloud in the Settings app to sync your notes."
        case .quotaExceeded: return "Your iCloud storage is full. Free up space or upgrade iCloud+ to keep syncing."
        case .serviceUnavailable, .requestRateLimited, .zoneBusy: return "iCloud is busy. Noting will try again shortly."
        default: return error.localizedDescription
        }
    }
}

// MARK: - CKSyncEngineDelegate

extension CloudSyncManager: CKSyncEngineDelegate {
    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard syncEngine === engine else { return } // from an engine that was stopped since
        switch event {
        case .stateUpdate(let update):
            saveState(update.stateSerialization)
        case .accountChange(let change):
            handleAccountChange(change)
        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions where deletion.zoneID == Self.zoneID {
                handleZoneDeleted(deletion.reason)
            }
        case .fetchedRecordZoneChanges(let changes):
            fetchedRecordCount += changes.modifications.count
            for modification in changes.modifications {
                handleFetched(modification.record)
            }
            for deletion in changes.deletions {
                handleFetchedDeletion(deletion.recordID)
            }
        case .sentRecordZoneChanges(let sent):
            handleSent(sent)
        case .willFetchChanges, .willSendChanges:
            status = .syncing
        case .didFetchChanges:
            markSynced()
        case .didSendChanges:
            try? fileManager.removeItem(at: uploadStagingURL)
            markSynced()
        default:
            break
        }
    }

    public func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard syncEngine === engine else { return nil }
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { recordID in
            await self.makeRecord(for: recordID)
        }
    }
}
