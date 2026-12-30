//
//  ScheduleStore.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

actor ScheduleStore {
    struct Entry: Sendable {
        // MARK: - Property
        let schedule: Schedule
        let standing: ScheduleStanding
        /// The file it is kept in, or the one that writes it.
        let file: URL
        let source: String
        /// What a file of settings writes, or nil of one that was made.
        var declaration: DeclaredSchedule?
        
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
        /// Those there are, whether or not they read and stand.
        let known: Set<ScheduleKey>
        /// Whether the folder was seen whole, so that there are no others.
        let isComplete: Bool
        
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
    let standingFile: URL
    
    private var files: SpecDirectory<MadeSchedule>
    private var made: [ScheduleKey: SpecDirectory<MadeSchedule>.Loaded] = [:]
    private var unread: Set<ScheduleKey> = []
    private var failureCache: [String: LoadFailure] = [:]
    /// Of the files that read, those whose id another file has.
    private var duplicates: [LoadFailure] = []
    private var scanFailures: [LoadFailure] = []
    private var written = DeclaredSchedules()
    /// Of those that are written or may be again.
    private var standings: [ScheduleKey: ScheduleStanding]
    /// What `standingFile` has of them.
    private var savedStandings: [ScheduleKey: ScheduleStanding]
    
    /// Those that are written, and those that were made but for the ones whose
    /// id is written.
    private var entries: [Entry] {
        written.schedules.compactMap { declaration in entry(of: declaration) }
            + made.filter { key, _ in declaration(of: key) == nil }.values.map(Self.entry(of:))
    }
    
    private var displaced: [LoadFailure] {
        made.compactMap { key, loaded in
            declaration(of: key).map { declaration in
                LoadFailure(
                    path: loaded.file.file.source,
                    reason: "'\(declaration.schedule.id)' is written in \(declaration.file.path), which stands:"
                        + " this one does not fire until one of the two gives up the id",
                    mtime: loaded.file.mtime
                )
            }
        }
    }
    
    private var currentSnapshot: Snapshot {
        Snapshot(
            entries: entries
                .sorted { lhs, rhs in lhs.schedule.id < rhs.schedule.id },
            failures: (Array(failureCache.values) + duplicates + scanFailures + displaced)
                .sorted { lhs, rhs in lhs.path < rhs.path }
        )
    }
    
    // MARK: - Initializer
    /// `standingFile` has what is kept of the schedules that are written.
    init(directory: URL, standingFile: URL) {
        self.directory = directory
        self.standingFile = standingFile
        self.files = SpecDirectory(directory: directory, kind: "schedule")
        self.savedStandings = Self.loadStandings(standingFile)
        self.standings = savedStandings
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
    
    /// Puts what the files of settings write in the place of what they wrote
    /// before. It answers the ids whose schedule is another now, and those
    /// under which what fired until now was of another than fires from here.
    @discardableResult
    func declare(_ declared: DeclaredSchedules) -> (changed: [String], renewed: Set<ScheduleKey>) {
        let held = Dictionary(uniqueKeysWithValues: written.schedules.map { one in (one.schedule.id, one) })
        let fresh = Dictionary(uniqueKeysWithValues: declared.schedules.map { one in (one.schedule.id, one) })
        
        read()
        
        let renewed = settle(under: declared)
        let changed = Set(held.keys).union(fresh.keys).filter { id in held[id] != fresh[id] }
        
        return (changed.sorted(), renewed)
    }
    
    @discardableResult
    func reload() -> Snapshot {
        read()
        settle(under: written)
        
        return currentSnapshot
    }
    
    func tickSnapshot() -> TickSnapshot {
        reload()
        
        return TickSnapshot(
            entries: entries,
            known: unread.union(made.keys).union(standings.keys),
            isComplete: scanFailures.isEmpty
        )
    }
    
    func lookup(_ id: String) -> Entry? {
        reload()
        
        return live(ScheduleKey(id))
    }
    
    /// Whether the schedule read before is still there, and no other made
    /// under its id since.
    func isKept(_ entry: Entry) -> Bool {
        reload()
        
        return live(entry.schedule.key)?.standing.createdAt == entry.standing.createdAt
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
        guard let schedule = lookup(id)?.schedule else {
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
    
    func setEnabled(id: String, enabled: Bool, authorizedWorkflow: String) throws {
        let entry = try requireLive(id)
        try requireIdentity(entry, id: id, authorizedWorkflow: authorizedWorkflow)
        
        guard entry.standing.isEnabled != enabled else { return }
        
        let key = entry.schedule.key
        let standing = entry.standing.enabled(enabled, at: Date())
        
        if entry.declaration == nil {
            try keep(standing, ofMade: key)
        } else {
            try keep(standings.merging([key: standing]) { _, next in next })
        }
    }
    
    /// Makes the schedule, enabled, as of the moment its trigger was read at.
    func create(_ schedule: Schedule, at moment: Date = Date()) throws {
        guard StoreScan.isSafeID(schedule.id) else {
            throw ProtocolError("schedule id must match [A-Za-z0-9._-], 1 to 250 of them, with no leading dot: '\(schedule.id)'")
        }
        
        switch observedIDState(schedule.id) {
        case .absent:
            break
        
        case let .live(entry):
            throw ProtocolError(
                entry.declaration.map { declaration in
                    "schedule id '\(schedule.id)' is taken: it is written in \(declaration.file.path)"
                } ?? "schedule id already exists: '\(schedule.id)'"
            )
        
        case .unknown(let reason):
            throw ProtocolError(
                "cannot prove schedule id '\(schedule.id)' is unused: \(reason); retry after resolving")
        }
        
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.write(
            MadeSchedule(schedule, standing: ScheduleStanding(from: moment, by: schedule.trigger)),
            toNew: directory.appendingPathComponent("\(schedule.id).\(StoreScan.specFileExtension)")
        )
    }
    
    func delete(id: String, authorizedWorkflow: String? = nil) throws {
        let entry = try requireLive(id)
        
        if let declaration = entry.declaration {
            let table = "[schedule.\(declaration.schedule.id.split(separator: ":").last ?? "")]"
            
            throw ProtocolError(
                declaration.package.map { package in
                    "schedule '\(id)' is written as \(table) in the package '\(package)' (\(declaration.file.path)): disable it, or turn the package off"
                } ?? "schedule '\(id)' is written as \(table) in \(declaration.file.path): take it out there, and reload"
            )
        }
        
        if let authorizedWorkflow {
            try requireIdentity(entry, id: id, authorizedWorkflow: authorizedWorkflow)
        }
        
        try FileManager.default.removeItem(at: entry.file)
        made.removeValue(forKey: entry.schedule.key)
    }
    
    // MARK: - Private
    // A schedule's id is where its file sits under the directory, without
    // the extension, so no two files hold one id.
    private static func id(of source: String) -> String {
        String(source.dropLast(StoreScan.specFileExtension.count + 1))
    }
    
    private static func schedule(decoding data: Data, of file: ObservedFile) throws -> MadeSchedule {
        let made = try YAMLSpec.decode(MadeSchedule.self, from: data)
        let source = file.file.source
        let id = id(of: source)
        
        guard made.schedule.id.isEmpty || made.schedule.id == id else {
            throw LoadRefusal(
                message: "schedule id '\(made.schedule.id)' must equal the file's path '\(id)': identity is where the file sits (rename the file or drop the id from the body)",
                line: "schedule id/path mismatch (\(source)): id '\(made.schedule.id)' vs path '\(id)'"
            )
        }
        
        return MadeSchedule(made.schedule.withID(id), standing: made.standing)
    }
    
    private static func entry(of loaded: SpecDirectory<MadeSchedule>.Loaded) -> Entry {
        Entry(
            schedule: loaded.value.schedule,
            standing: loaded.value.standing,
            file: loaded.file.file.url,
            source: loaded.file.file.source
        )
    }
    
    /// What the files of the folder hold.
    private func read() {
        var ledger = LoadFailureLedger(prior: failureCache)
        let reading = files.read(recording: &ledger) { file, data in
            try Self.schedule(decoding: data, of: file)
        }
        
        failureCache = ledger.fresh
        unread = Set(failureCache.keys.map { source in ScheduleKey(Self.id(of: source)) })
        scanFailures = reading.scanFailures
        made = [:]
        duplicates = []
        
        // A file system that tells the case of letters apart holds more than one
        // file of an id.
        for loaded in reading.loaded.sorted(by: { lhs, rhs in lhs.file.file.source < rhs.file.file.source }) {
            let key = loaded.value.schedule.key
            
            if let other = made[key] {
                duplicates.append(LoadFailure(
                    path: loaded.file.file.source,
                    reason: "'\(loaded.value.schedule.id)' is one id with that of \(other.file.file.source), which stands",
                    mtime: loaded.file.mtime
                ))
            } else {
                made[key] = loaded
            }
        }
        
        FileHandle.standardError.write(Data(ledger.announcement.utf8))
    }
    
    /// Settles which schedule stands under each id with these written, and
    /// answers the ones that are another than before.
    @discardableResult
    private func settle(under declared: DeclaredSchedules) -> Set<ScheduleKey> {
        let settlement = ScheduleSettlement(
            made: made.mapValues(\.value),
            unread: unread,
            written: declared,
            kept: standings,
            at: Date()
        )
        
        for (key, standing) in settlement.made where standing != made[key]?.value.standing {
            do {
                try keep(standing, ofMade: key)
            } catch {
                made[key]?.value.standing = standing
                FileHandle.standardError.write(Data(
                    "forge: since when schedule '\(key.text)' counts was not saved: \(error)\n".utf8))
            }
        }
        
        do {
            try keep(settlement.written)
        } catch {
            FileHandle.standardError.write(Data(
                "forge: what is kept of the schedules that are written was not saved (\(standingFile.path)): \(error)\n".utf8))
        }
        
        standings = settlement.written
        written = declared
        
        return settlement.renewed
    }
    
    private func declaration(of key: ScheduleKey) -> DeclaredSchedule? {
        written.schedules.first { declaration in declaration.schedule.key == key }
    }
    
    private func entry(of declaration: DeclaredSchedule) -> Entry? {
        standings[declaration.schedule.key].map { standing in
            Entry(
                schedule: declaration.schedule,
                standing: standing,
                file: declaration.file,
                source: declaration.file.path,
                declaration: declaration
            )
        }
    }
    
    /// The schedule that stands under the key.
    private func live(_ key: ScheduleKey) -> Entry? {
        if let declaration = declaration(of: key) { return entry(of: declaration) }
        
        return made[key].map(Self.entry(of:))
    }
    
    private func observedIDState(_ id: String) -> IDState {
        reload()
        
        let key = ScheduleKey(id)
        
        if let entry = live(key) { return .live(entry) }
        
        if written.isSkipped(key) {
            return .unknown(reason: "a table that is skipped writes it (see daemon.status reasons)")
        }
        
        if unread.contains(key) {
            return .unknown(
                reason: "declaration file for '\(id)' exists but failed to load (see schedule.list failures)"
            )
        }
        
        if !scanFailures.isEmpty {
            return .unknown(
                reason: "declaration set could not be fully enumerated this reload (directory unobservable)"
            )
        }
        
        return .absent
    }
    
    private func requireLive(_ id: String) throws -> Entry {
        switch observedIDState(id) {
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
    
    /// Keeps the standing in the file of the schedule, which was made.
    private func keep(_ standing: ScheduleStanding, ofMade key: ScheduleKey) throws {
        guard var loaded = made[key] else { return }
        
        loaded.value.standing = standing
        
        try YAMLSpec.encode(loaded.value).write(to: loaded.file.file.url, options: .atomic)
        made[key] = loaded
    }
    
    /// Keeps the standings of those that are written.
    private func keep(_ next: [ScheduleKey: ScheduleStanding]) throws {
        guard next != savedStandings else { return }
        
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        
        let object = Dictionary(uniqueKeysWithValues: next.map { key, standing in (key.text, standing) })
        
        try FileManager.default.createDirectory(
            at: standingFile.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try encoder.encode(object).write(to: standingFile, options: .atomic)
        savedStandings = next
        standings = next
    }
    
    private static func loadStandings(_ path: URL) -> [ScheduleKey: ScheduleStanding] {
        guard FileManager.default.fileExists(atPath: path.path) else { return [:] }
        
        do {
            let object = try JSONDecoder().decode([String: ScheduleStanding].self, from: Data(contentsOf: path))
            
            return Dictionary(
                object.map { id, standing in (ScheduleKey(id), standing) },
                uniquingKeysWith: { one, _ in one }
            )
        } catch {
            FileHandle.standardError.write(Data(
                "forge: '\(path.path)' does not read: each schedule that is written counts from now, and is enabled: \(error)\n".utf8))
            
            return [:]
        }
    }
    
    /// Writes the file where there is none.
    private static func write(_ made: MadeSchedule, toNew url: URL) throws {
        let temporary = url.deletingLastPathComponent()
            .appendingPathComponent(".tmp-\(UUID().uuidString)")
        
        try YAMLSpec.encode(made).write(to: temporary)
        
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
}
