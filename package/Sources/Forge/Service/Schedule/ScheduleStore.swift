//
//  ScheduleStore.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Yams

actor ScheduleStore {
    struct Entry: Sendable {
        // MARK: - Property
        let schedule: Schedule
        // When the schedule was created: `create` writes its file, and the
        // daemon writes it no more.
        let mtime: Date
        // When it was last enabled, or nil where it has been since its
        // creation or is not.
        let enabledAt: Date?
        let path: URL
        let source: String
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct Snapshot: Sendable {
        // MARK: - Property
        let entries: [Entry]
        let failures: [LoadFailure]
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct TickSnapshot: Sendable {
        // MARK: - Property
        let entries: [Entry]
        let declaredIDs: Set<String>
        let declarationsComplete: Bool
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    enum IDState {
        case live(Entry)
        case unknown(reason: String)
        case absent
    }
    
    // MARK: - Property
    let directory: URL
    let enabledFile: URL
    
    private var files: SpecDirectory<Entry>
    private var cache: [String: Entry] = [:]
    private var enabledIDs: [String: Enablement]
    private var enabledFailure: LoadFailure?
    private var failureCache: [String: LoadFailure] = [:]
    private var scanFailures: [LoadFailure] = []
    private var failedIDs: Set<String> = []
    private var scanIncomplete = false
    
    private var currentSnapshot: Snapshot {
        Snapshot(
            entries: cache.values
                .map { entry in effective(entry) }
                .sorted { lhs, rhs in lhs.schedule.id < rhs.schedule.id },
            failures: (
                Array(failureCache.values)
                    + scanFailures
                    + (enabledFailure.map { failure in [failure] } ?? [])
            )
                .sorted { lhs, rhs in lhs.path < rhs.path }
        )
    }
    
    // MARK: - Initializer
    init(directory: URL, enabledFile: URL) {
        self.directory = directory
        self.enabledFile = enabledFile
        self.files = SpecDirectory(directory: directory, kind: "schedule")
        (self.enabledIDs, self.enabledFailure) = Self.loadEnabled(enabledFile)
    }
    
    // MARK: - Public
    func ensureDirectory() {
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        } catch {
            FileHandle.standardError.write(Data(
                "forge: schedule directory could not be created (\(directory.path)): \(error); declarations will read as unobserved\n".utf8))
        }
    }
    
    @discardableResult
    func reload() async -> Snapshot {
        var ledger = LoadFailureLedger(prior: failureCache)
        let reading = files.read(recording: &ledger) { file, data in
            try Self.entry(decoding: data, of: file)
        }
        
        failureCache = ledger.fresh
        failedIDs = Set(failureCache.keys.map(Self.id(of:)))
        scanFailures = reading.scanFailures
        scanIncomplete = !reading.scanFailures.isEmpty
        cache = Dictionary(uniqueKeysWithValues: reading.loaded.map { loaded in (loaded.value.schedule.id, loaded.value) })
        FileHandle.standardError.write(Data(ledger.announcement.utf8))
        
        return currentSnapshot
    }
    
    func all() async -> [Schedule] {
        await reload().entries.map(\.schedule)
    }
    
    func tickSnapshot() async -> TickSnapshot {
        await reload()
        
        return TickSnapshot(
            entries: cache.values.map { entry in effective(entry) },
            declaredIDs: Set(cache.keys).union(failedIDs),
            declarationsComplete: !scanIncomplete
        )
    }
    
    func lookup(_ id: String) async -> Schedule? {
        await reload()
        
        return cached(id).map { entry in effective(entry).schedule }
    }
    
    /// Whether the schedule read before is still there, and no other made
    /// under its id since.
    func isKept(_ entry: Entry) async -> Bool {
        await reload()
        
        return cache[entry.schedule.id]?.mtime == entry.mtime
    }
    
    // The schedule `id`, when the caller may dispatch its workflow: control
    // of a schedule is dispatch of the workflow it fires.
    func requireControl(
        of id: String,
        claims: TokenClaims,
        policyStore: PolicyStore,
        workRegistry: WorkRegistry,
        context: String
    ) async throws -> Schedule {
        guard let schedule = await lookup(id) else {
            throw ProtocolError("\(context): schedule not found: \(id)")
        }
        
        try await DispatchAuthorization.requireDispatch(
            claims: claims,
            workflow: schedule.workflow,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: context
        )
        
        return schedule
    }
    
    func setEnabled(id: String, enabled: Bool, authorizedWorkflow: String) async throws {
        let entry = try await requireLive(id)
        try requireIdentity(entry, id: id, authorizedWorkflow: authorizedWorkflow)
        
        let workflow = entry.schedule.workflow

        guard enabledIDs[id]?.workflow != (enabled ? workflow : nil) else { return }

        var next = enabledIDs
        next[id] = enabled ? Enablement(workflow: workflow, enabledAt: Date()) : nil

        try persistEnabled(next)
    }
    
    @discardableResult
    func create(_ schedule: Schedule) async throws -> Schedule {
        guard StoreScan.isSafeID(schedule.id) else {
            throw ProtocolError("schedule id must match [A-Za-z0-9._-], 1 to 250 of them, with no leading dot: '\(schedule.id)'")
        }
        
        switch await observedIDState(schedule.id) {
        case .absent:
            break
        
        case .live:
            throw ProtocolError("schedule id already exists: '\(schedule.id)'")
        
        case .unknown(let reason):
            throw ProtocolError(
                "cannot prove schedule id '\(schedule.id)' is unused: \(reason); retry after resolving")
        }
        
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(
            schedule,
            to: directory.appendingPathComponent("\(schedule.id).\(StoreScan.specFileExtension)")
        )
        
        if schedule.enabled {
            var next = enabledIDs
            next[schedule.id] = Enablement(workflow: schedule.workflow, enabledAt: nil)
            
            do {
                try persistEnabled(next)
            } catch {
                throw ProtocolError(
                    "schedule '\(schedule.id)' created but enabling failed (\(error)); it stays disabled; retry with schedule.set_enabled")
            }
        }
        
        return schedule
    }
    
    func delete(id: String, authorizedWorkflow: String? = nil) async throws {
        let entry = try await requireLive(id)
        
        if let authorizedWorkflow {
            try requireIdentity(entry, id: id, authorizedWorkflow: authorizedWorkflow)
        }
        
        try FileManager.default.removeItem(at: entry.path)
        cache.removeValue(forKey: id)
        
        if enabledIDs[id] != nil {
            var next = enabledIDs
            next.removeValue(forKey: id)
            
            do {
                try persistEnabled(next)
            } catch {
                FileHandle.standardError.write(Data(
                    "forge: schedule enabled-ledger prune failed (\(id)): \(error)\n".utf8))
            }
        }
    }
    
    // MARK: - Private
    // A schedule's id is where its file sits under the directory, without
    // the extension, so no two files hold one id.
    private static func id(of source: String) -> String {
        String(source.dropLast(StoreScan.specFileExtension.count + 1))
    }
    
    private static func entry(decoding data: Data, of file: ObservedFile) throws -> Entry {
        var schedule = try YAMLSpec.decode(Schedule.self, from: data)
        let source = file.file.source
        let id = id(of: source)
        
        if schedule.id.isEmpty { schedule = schedule.withID(id) }
        
        guard schedule.id == id else {
            throw LoadRefusal(
                message: "schedule id '\(schedule.id)' must equal the file's path '\(id)': identity is where the file sits (rename the file or drop the id from the body)",
                line: "schedule id/path mismatch (\(source)): id '\(schedule.id)' vs path '\(id)'"
            )
        }
        
        return Entry(
            schedule: schedule,
            mtime: file.mtime,
            enabledAt: nil,
            path: file.file.url,
            source: source
        )
    }
    
    private func cached(_ id: String) -> Entry? {
        cache[id] ?? cache.values.first { entry in StoreScan.isSameID(entry.schedule.id, id) }
    }
    
    private func observedIDState(_ id: String) async -> IDState {
        await reload()
        
        if let entry = cached(id) { return .live(entry) }
        
        if failedIDs.contains(where: { failed in StoreScan.isSameID(failed, id) }) {
            return .unknown(
                reason: "declaration file for '\(id)' exists but failed to load (see schedule.list failures)"
            )
        }
        
        if scanIncomplete {
            return .unknown(
                reason: "declaration set could not be fully enumerated this reload (directory unobservable)"
            )
        }
        
        return .absent
    }
    
    private func requireLive(_ id: String) async throws -> Entry {
        switch await observedIDState(id) {
        case .live(let entry):
            return entry
        
        case .unknown(let reason):
            throw ProtocolError("schedule '\(id)' state unknown: \(reason); retry after resolving")
        
        case .absent:
            throw ProtocolError("schedule not found: \(id)")
        }
    }
    
    private func requireIdentity(
        _ entry: Entry,
        id: String,
        authorizedWorkflow: String
    ) throws {
        guard entry.schedule.workflow == authorizedWorkflow else {
            throw ProtocolError(
                "schedule '\(id)' now points at workflow '\(entry.schedule.workflow)' (authorized against '\(authorizedWorkflow)'); the definition changed underneath; re-read and retry")
        }
    }
    
    private func effective(_ entry: Entry) -> Entry {
        // A schedule reads as disabled from its file.
        guard
            let enablement = enabledIDs[entry.schedule.id],
                enablement.workflow == entry.schedule.workflow
        else {
            return entry
        }

        return Entry(
            schedule: entry.schedule.withEnabled(true),
            mtime: entry.mtime,
            enabledAt: enablement.enabledAt,
            path: entry.path,
            source: entry.source
        )
    }
    
    private func persistEnabled(_ next: [String: Enablement]) throws {
        try Self.writeEnabled(next, to: enabledFile)
        enabledIDs = next
        enabledFailure = nil
    }
    
    private func write(_ schedule: Schedule, to url: URL) throws {
        let data = try JSONEncoder().encode(schedule)
        var object = try JSONSerialization.jsonObject(with: data)
        
        if var dictionary = object as? [String: Any] {
            dictionary.removeValue(forKey: "id")
            object = dictionary
        }
        
        let text = try Yams.serialize(node: Self.quotedNode(from: object))
        let temporary = url.deletingLastPathComponent()
            .appendingPathComponent(".tmp-\(UUID().uuidString)")
        
        try Data(text.utf8).write(to: temporary)
        
        do {
            try FileManager.default.moveItem(at: temporary, to: url)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            
            if FileManager.default.fileExists(atPath: url.path) {
                throw ProtocolError(
                    "schedule file '\(url.lastPathComponent)' already exists; refusing to overwrite an existing declaration")
            }
            
            throw error
        }
    }
    
    private static func quotedNode(from any: Any) throws -> Node {
        switch any {
        case let dictionary as [String: Any]:
            let pairs = try dictionary
                .sorted { lhs, rhs in lhs.key < rhs.key }
                .map { pair in
                    (Node(pair.key, Tag(.str), .doubleQuoted), try quotedNode(from: pair.value))
                }
            
            return Node(pairs, Tag(.map))
        
        case let array as [Any]:
            return Node(try array.map(quotedNode(from:)), Tag(.seq))
        
        case let string as String:
            return Node(string, Tag(.str), .doubleQuoted)
        
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return Node(number.boolValue ? "true" : "false")
            }
            
            return Node("\(number)")
        
        case is NSNull:
            return Node("null")
        
        default:
            throw EncodingError.invalidValue(
                any,
                EncodingError.Context(
                    codingPath: [],
                    debugDescription: "unrepresentable value in schedule serialization: \(type(of: any))"
                )
            )
        }
    }
    
    private static func writeEnabled(_ ids: [String: Enablement], to path: URL) throws {
        let data = try JSONSerialization.data(
            withJSONObject: ids.mapValues(\.json),
            options: [.sortedKeys, .prettyPrinted]
        )
        
        try FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: path, options: .atomic)
    }
    
    private static func loadEnabled(_ path: URL) -> ([String: Enablement], LoadFailure?) {
        let data: Data
        
        do {
            data = try Data(contentsOf: path)
        } catch {
            if !FileManager.default.fileExists(atPath: path.path) { return ([:], nil) }
            
            return ([:], surfaceLedgerFailure(path, "unreadable: \(error)", quarantining: nil))
        }
        
        let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let ids = raw?.compactMapValues(Enablement.init(json:))

        guard let ids, ids.count == raw?.count else {
            let quarantine = path.deletingLastPathComponent().appendingPathComponent(
                path.lastPathComponent + ".corrupt-\(UInt64(Date().timeIntervalSince1970))"
            )
            let moved = (try? FileManager.default.moveItem(at: path, to: quarantine)) != nil
            
            return ([:], surfaceLedgerFailure(
                path,
                "unparseable: expected a JSON {id: {workflow, enabled_at}} object",
                quarantining: moved ? quarantine.lastPathComponent : nil
            ))
        }
        
        return (ids, nil)
    }
    
    private static func surfaceLedgerFailure(
        _ path: URL,
        _ reason: String,
        quarantining quarantine: String?
    ) -> LoadFailure {
        let suffix = quarantine.map { name in " (preserved as '\(name)')" } ?? ""
        
        FileHandle.standardError.write(Data(
            "forge: schedule enabled-ledger '\(path.path)' \(reason)\(suffix); treating every schedule as disabled until the ledger is rewritten\n".utf8))
        
        return LoadFailure(
            path: path.lastPathComponent,
            reason: "enabled-ledger \(reason)\(suffix)",
            mtime: .distantPast
        )
    }
}
