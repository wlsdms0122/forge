//
//  ScheduleStore.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

/// The schedules there are. What is held here is what fires, and the files are
/// what is left of it past the end of the daemon, so they are read as the daemon
/// starts and as somebody asks for it.
actor ScheduleStore {
    struct Entry: Sendable {
        // MARK: - Property
        let schedule: Schedule
        let standing: ScheduleStanding
        /// Its own for as long as it is there, and of no other under its id.
        let number: Int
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
        /// In the order of their ids.
        let entries: [Entry]
        /// The files that give no schedule and are to be mended, as of the last
        /// reading.
        let unusable: [LoadFailure]
        /// Those that were made and whose id is written.
        let displaced: [LoadFailure]
        /// Those there are, whether or not they read and stand.
        let known: Set<ScheduleKey>
        /// Whether the folder was seen whole, so that there are no others.
        let isComplete: Bool
        
        var failures: [LoadFailure] {
            (unusable + displaced).sorted { lhs, rhs in lhs.path < rhs.path }
        }
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    /// What another reading changed, by the ids.
    struct Change: Sendable {
        // MARK: - Property
        let added: [String]
        let removed: [String]
        /// Those that were there and are, with another definition, enabled where
        /// they were not or the other way, or kept elsewhere.
        let changed: [String]
        /// Those whose tables in the files of settings are others than before.
        let written: [String]
        /// Those under which what fired until now was of another schedule than
        /// fires from here.
        let renewed: Set<ScheduleKey>
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    /// One that was made, and its file.
    private struct Made {
        // MARK: - Property
        var value: MadeSchedule
        let file: URL
        let source: String
        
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
    nonisolated let directory: URL
    nonisolated let standingFile: URL
    
    private var made: [ScheduleKey: Made] = [:]
    /// The number of each that stands.
    private var numbers: [ScheduleKey: Int] = [:]
    private var lastNumber = 0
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
    
    /// Those that stand.
    private var entries: [Entry] { numbers.keys.compactMap(live) }
    
    private var displaced: [LoadFailure] {
        made.compactMap { key, one in
            declaration(of: key).map { declaration in
                LoadFailure(
                    path: one.source,
                    reason: "'\(declaration.schedule.id)' is written in \(declaration.file.path), which stands:"
                        + " this one does not fire until one of the two gives up the id",
                    mtime: Self.lastChange(of: one.file)
                )
            }
        }
    }
    
    // MARK: - Initializer
    /// `standingFile` has what is kept of the schedules that are written.
    init(directory: URL, standingFile: URL) {
        self.directory = directory
        self.standingFile = standingFile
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
    
    /// Reads the folder and puts what the files of settings write in the place
    /// of what they wrote before.
    @discardableResult
    func reload(with declared: DeclaredSchedules) -> Change {
        let held = Dictionary(uniqueKeysWithValues: entries.map { entry in (entry.schedule.key, entry) })
        let tables = Dictionary(uniqueKeysWithValues: written.schedules.map { one in (one.schedule.id, one) })
        let freshTables = Dictionary(uniqueKeysWithValues: declared.schedules.map { one in (one.schedule.id, one) })
        
        read()
        
        let renewed = settle(under: declared)
        let standing = Set(made.keys).union(declared.schedules.map(\.schedule.key))
        
        numbers = Dictionary(uniqueKeysWithValues: standing.map { key in
            (key, renewed.contains(key) ? nextNumber() : numbers[key] ?? nextNumber())
        })
        
        let fresh = Dictionary(uniqueKeysWithValues: entries.map { entry in (entry.schedule.key, entry) })
        
        return Change(
            added: fresh.filter { key, _ in held[key] == nil }.values.map(\.schedule.id).sorted(),
            removed: held.filter { key, _ in fresh[key] == nil }.values.map(\.schedule.id).sorted(),
            changed: fresh.filter { key, entry in held[key].map { one in Self.differ(one, entry) } ?? false }
                .values.map(\.schedule.id).sorted(),
            written: Set(tables.keys).union(freshTables.keys)
                .filter { id in tables[id] != freshTables[id] }.sorted(),
            renewed: renewed
        )
    }
    
    func snapshot() -> Snapshot {
        Snapshot(
            entries: entries.sorted { lhs, rhs in lhs.schedule.id < rhs.schedule.id },
            unusable: (Array(failureCache.values) + duplicates + scanFailures)
                .sorted { lhs, rhs in lhs.path < rhs.path },
            displaced: displaced,
            known: unread.union(made.keys).union(standings.keys),
            isComplete: scanFailures.isEmpty
        )
    }
    
    func lookup(_ id: String) -> Entry? { live(ScheduleKey(id)) }
    
    /// Whether the schedule is still there, and no other under its id since.
    func isKept(_ entry: Entry) -> Bool { numbers[entry.schedule.key] == entry.number }
    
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
            guard var one = made[key] else { return }
            
            one.value.standing = standing
            
            try Self.save(one)
            made[key] = one
        } else {
            let next = standings.merging([key: standing]) { _, next in next }
            
            try save(next)
            standings = next
        }
    }
    
    /// Refuses an id under which no schedule can be made.
    func requireFree(_ id: String) throws {
        guard StoreScan.isSafeID(id) else {
            throw ProtocolError("schedule id must match [A-Za-z0-9._-], 1 to 250 of them, with no leading dot: '\(id)'")
        }
        
        switch state(of: id) {
        case .absent:
            break
        
        case let .live(entry):
            throw ProtocolError(
                entry.declaration.map { declaration in
                    "schedule id '\(id)' is taken: it is written in \(declaration.file.path)"
                } ?? "schedule id already exists: '\(id)'"
            )
        
        case .unknown(let reason):
            throw ProtocolError(
                "cannot prove schedule id '\(id)' is unused: \(reason); mend it and reload")
        }
    }
    
    /// Makes the schedule, enabled, as of the moment its trigger was read at.
    func create(_ schedule: Schedule, at moment: Date = Date()) throws {
        try requireFree(schedule.id)
        
        let source = "\(schedule.id).\(StoreScan.specFileExtension)"
        let file = directory.appendingPathComponent(source)
        let data = try YAMLSpec.encode(
            MadeSchedule(schedule, standing: ScheduleStanding(from: moment, by: schedule.trigger)))
        // What the file says of it, which has seconds alone of a time and one
        // spelling of a number, so that reading it again finds no other.
        let value = try Self.schedule(decoding: data, of: source)
        
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.write(data, toNew: file)
        
        made[schedule.key] = Made(value: value, file: file, source: source)
        numbers[schedule.key] = nextNumber()
    }
    
    /// Puts the fields in the place of those of the schedule, and answers what it
    /// is from then on. With another trigger it counts from the moment.
    func update(
        id: String,
        with fields: ScheduleFields,
        by principal: String,
        at moment: Date,
        authorizedWorkflow: String
    ) throws -> Schedule {
        let entry = try requireLive(id)
        try requireMade(entry, id: id, inPackage: "the package alone changes it", inFile: "change it there, and reload")
        try requireIdentity(entry, id: id, authorizedWorkflow: authorizedWorkflow)
        
        let next = entry.schedule.changed(with: fields, by: principal)
        let data = try YAMLSpec.encode(
            MadeSchedule(next, standing: entry.standing.counting(by: next.trigger, at: moment)))
        let value = try Self.schedule(decoding: data, of: entry.source)
        
        try data.write(to: entry.file, options: .atomic)
        made[entry.schedule.key] = Made(value: value, file: entry.file, source: entry.source)
        
        return value.schedule
    }
    
    func delete(id: String, authorizedWorkflow: String? = nil) throws {
        let entry = try requireLive(id)
        try requireMade(
            entry, id: id, inPackage: "disable it, or turn the package off", inFile: "take it out there, and reload")
        
        if let authorizedWorkflow {
            try requireIdentity(entry, id: id, authorizedWorkflow: authorizedWorkflow)
        }
        
        try remove(entry)
    }
    
    /// Deletes the one that has fired for the only time, where it is still the
    /// one read before and fires then, and answers whether it was.
    func deleteSpent(_ entry: Entry) throws -> Bool {
        guard isKept(entry), live(entry.schedule.key)?.schedule.trigger == entry.schedule.trigger else { return false }
        
        try remove(entry)
        
        return true
    }
    
    // MARK: - Private
    // A schedule's id is where its file sits under the directory, without
    // the extension, so no two files hold one id.
    private static func id(of source: String) -> String {
        String(source.dropLast(StoreScan.specFileExtension.count + 1))
    }
    
    private static func schedule(decoding data: Data, of source: String) throws -> MadeSchedule {
        let made = try YAMLSpec.decode(MadeSchedule.self, from: data)
        let id = id(of: source)
        
        guard made.schedule.id.isEmpty || made.schedule.id == id else {
            throw LoadRefusal(
                message: "schedule id '\(made.schedule.id)' must equal the file's path '\(id)': identity is where the file sits (rename the file or drop the id from the body)",
                line: "schedule id/path mismatch (\(source)): id '\(made.schedule.id)' vs path '\(id)'"
            )
        }
        
        return MadeSchedule(made.schedule.withID(id), standing: made.standing)
    }
    
    /// Whether one is another than the other, but for since when it counts.
    private static func differ(_ one: Entry, _ other: Entry) -> Bool {
        one.schedule != other.schedule
            || one.standing.isEnabled != other.standing.isEnabled
            || one.declaration != other.declaration
    }
    
    private static func lastChange(of file: URL) -> Date {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        
        return attributes?[.modificationDate] as? Date ?? .distantPast
    }
    
    private func nextNumber() -> Int {
        lastNumber += 1
        
        return lastNumber
    }
    
    /// Takes one that was made away. A file that is gone already is as good.
    private func remove(_ entry: Entry) throws {
        do {
            try FileManager.default.removeItem(at: entry.file)
        } catch CocoaError.fileNoSuchFile {
        }
        
        made.removeValue(forKey: entry.schedule.key)
        numbers.removeValue(forKey: entry.schedule.key)
    }
    
    /// What the files of the folder hold. Where the folder is not seen, what was
    /// held of it stays.
    private func read() {
        var ledger = LoadFailureLedger(prior: failureCache)
        var files = SpecDirectory<MadeSchedule>(directory: directory, kind: "schedule")
        let reading = files.read(recording: &ledger) { file, data in
            try Self.schedule(decoding: data, of: file.file.source)
        }
        let unseen = made.filter { _, one in
            reading.obstructions.contains { obstruction in obstruction.covers(source: one.source) }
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
                    reason: "'\(loaded.value.schedule.id)' is one id with that of \(other.source), which stands",
                    mtime: loaded.file.mtime
                ))
            } else {
                made[key] = Made(value: loaded.value, file: loaded.file.file.url, source: loaded.file.file.source)
            }
        }
        
        made.merge(unseen) { seen, _ in seen }
        
        FileHandle.standardError.write(Data(ledger.announcement.utf8))
    }
    
    /// Settles which schedule stands under each id with these written, and
    /// answers the ones that are another than before.
    private func settle(under declared: DeclaredSchedules) -> Set<ScheduleKey> {
        let settlement = ScheduleSettlement(
            made: made.mapValues(\.value),
            unread: unread,
            written: declared,
            kept: standings,
            at: Date()
        )
        
        standings = settlement.written
        written = declared
        
        // The files of those that were made say since when they count only once
        // it is written which of them stand. Read again the other way round, one
        // that is back would be back anew, and would fire a slot it has fired.
        do {
            try save(standings)
        } catch {
            FileHandle.standardError.write(Data(
                "forge: what is kept of the schedules that are written was not saved (\(standingFile.path)): \(error)\n".utf8))
        }
        
        for (key, standing) in settlement.made where standing != made[key]?.value.standing {
            made[key]?.value.standing = standing
            
            guard let one = made[key], savedStandings == standings else { continue }
            
            do {
                try Self.save(one)
            } catch {
                FileHandle.standardError.write(Data(
                    "forge: since when schedule '\(key.text)' counts was not saved: \(error)\n".utf8))
            }
        }
        
        return settlement.renewed
    }
    
    private func declaration(of key: ScheduleKey) -> DeclaredSchedule? {
        written.schedules.first { declaration in declaration.schedule.key == key }
    }
    
    /// The schedule that stands under the key.
    private func live(_ key: ScheduleKey) -> Entry? {
        guard let number = numbers[key] else { return nil }
        
        if let declaration = declaration(of: key) {
            return standings[key].map { standing in
                Entry(
                    schedule: declaration.schedule,
                    standing: standing,
                    number: number,
                    file: declaration.file,
                    source: declaration.file.path,
                    declaration: declaration
                )
            }
        }
        
        return made[key].map { one in
            Entry(
                schedule: one.value.schedule,
                standing: one.value.standing,
                number: number,
                file: one.file,
                source: one.source
            )
        }
    }
    
    private func state(of id: String) -> IDState {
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
                reason: "declaration set could not be fully enumerated as it was last read (directory unobservable)"
            )
        }
        
        return .absent
    }
    
    private func requireLive(_ id: String) throws -> Entry {
        switch state(of: id) {
        case .live(let entry):
            return entry
        
        case .unknown(let reason):
            throw ProtocolError("schedule '\(id)' state unknown: \(reason); mend it and reload")
        
        case .absent:
            throw ProtocolError("schedule not found: \(id)")
        }
    }
    
    /// Refuses one that a file of settings writes, with what to do in its place.
    private func requireMade(_ entry: Entry, id: String, inPackage: String, inFile: String) throws {
        guard let declaration = entry.declaration else { return }
        
        let table = "[schedule.\(declaration.schedule.id.split(separator: ":").last ?? "")]"
        
        throw ProtocolError(
            declaration.package.map { package in
                "schedule '\(id)' is written as \(table) in the package '\(package)' (\(declaration.file.path)): \(inPackage)"
            } ?? "schedule '\(id)' is written as \(table) in \(declaration.file.path): \(inFile)"
        )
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
    
    private static func save(_ made: Made) throws {
        try YAMLSpec.encode(made.value).write(to: made.file, options: .atomic)
    }
    
    /// Writes the standings of those that are written, where the file has others.
    private func save(_ next: [ScheduleKey: ScheduleStanding]) throws {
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
    private static func write(_ data: Data, toNew url: URL) throws {
        let temporary = url.deletingLastPathComponent()
            .appendingPathComponent(".tmp-\(UUID().uuidString)")
        
        try data.write(to: temporary)
        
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
