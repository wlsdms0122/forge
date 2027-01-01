//
//  SessionJournal.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Darwin
import Foundation

/// Per-session rolling journal stored under `<sessions>/.journal/<name>.json`
/// with owner-only (`0600`) permissions from creation. Records backend-agnostic
/// turn events so a renewed conversation can summarize prior work when the old
/// conversation cannot be asked.
struct SessionJournal: Sendable {
    // MARK: - Property
    /// Hidden subfolder under the session store directory; `.` is disallowed in
    /// `SessionName`, so journals never collide with session records or listing.
    static let folderName = ".journal"
    static let defaultMaximumBytes = 256 * 1024
    static let defaultMaximumRenderCharacters = 120_000
    
    static let promptCharacterLimit = 16_000
    static let messageCharacterLimit = 16_000
    static let toolInputCharacterLimit = 1_000
    static let toolOutputCharacterLimit = 1_500
    static let addedContextCharacterLimit = 16_000
    static let errorCharacterLimit = 1_000
    
    private static let truncationMarker = " [truncated]"
    private static let fileMode: mode_t = 0o600
    private static let directoryMode = 0o700
    
    let root: URL
    let maximumBytes: Int
    
    // MARK: - Initializer
    init(sessionsDirectory: URL, maximumBytes: Int = defaultMaximumBytes) {
        self.root = sessionsDirectory.appendingPathComponent(Self.folderName, isDirectory: true)
        self.maximumBytes = max(1, maximumBytes)
    }
    
    // MARK: - Public
    static func capped(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        
        return String(text.prefix(limit)) + truncationMarker
    }
    
    static func entry(for event: AgentTurnEvent) -> SessionJournalEntry {
        switch event {
        case let .message(text):
            return .message(capped(text, limit: messageCharacterLimit))
        
        case let .toolStarted(use):
            let input = use.input == .null ? nil : (try? use.input.text()).map { text in
                capped(text, limit: toolInputCharacterLimit)
            }
            
            return .toolStart(
                id: use.id,
                name: use.name,
                command: use.command.map { command in capped(command, limit: toolInputCharacterLimit) },
                input: input,
                subagent: use.isSubagents
            )
        
        case let .toolEnded(use, outcome):
            return .toolEnd(
                id: use.id,
                name: use.name,
                status: outcome.status.rawValue,
                output: capped(outcome.output, limit: toolOutputCharacterLimit)
            )
        
        case let .contextAdded(use, text):
            return .contextAdded(
                id: use.id,
                name: use.name,
                text: capped(text, limit: addedContextCharacterLimit)
            )
        }
    }
    
    func file(of name: SessionName) -> URL {
        root.appendingPathComponent("\(name.rawValue).\(SessionName.recordExtension)")
    }
    
    /// Appends one entry, ensuring a newline boundary after any crash-truncated
    /// line and trimming the file if it exceeds `maximumBytes`.
    func append(_ entry: SessionJournalEntry, for name: SessionName) throws {
        let url = file(of: name)
        try createParentDirectory(of: url)
        
        let line = try Self.encodeLine(entry)
        try appendLine(line, to: url)
        
        if fileSize(of: url) > maximumBytes {
            try trim(name)
        }
    }
    
    /// Replaces the journal with a single summary entry representing the start
    /// of a renewed conversation.
    func replace(for name: SessionName, withSummary summary: String) throws {
        let url = file(of: name)
        try createParentDirectory(of: url)
        
        let line = try Self.encodeLine(.summary(summary))
        try writeAtomically(line, to: url)
    }
    
    /// Reads all valid entries in order, ignoring any incomplete or corrupted
    /// lines left by a crash.
    func read(_ name: SessionName) -> [SessionJournalEntry] {
        let url = file(of: name)
        
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return [] }
        
        let decoder = JSONDecoder()
        
        return data.split(separator: 0x0A, omittingEmptySubsequences: true).compactMap { slice in
            try? decoder.decode(SessionJournalEntry.self, from: Data(slice))
        }
    }
    
    func delete(_ name: SessionName) {
        let url = file(of: name)
        
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        
        try? FileManager.default.removeItem(at: url)
        removeEmptyDirectories(above: url)
    }
    
    /// Renders journal entries into chronological text suitable for a summary
    /// turn, shrinking tool payloads before dropping prompts, added context,
    /// or replies, and preserving any leading summary.
    static func render(
        _ entries: [SessionJournalEntry],
        maximumCharacters: Int = defaultMaximumRenderCharacters
    ) -> String? {
        guard !entries.isEmpty else { return nil }
        
        let endedToolIDs = Set(entries.compactMap { entry -> String? in
            guard case let .toolEnd(id, _, _, _) = entry else { return nil }
            
            return id
        })
        var working = entries
        var blocks = working.map { entry in format(entry, endedToolIDs: endedToolIDs) }
        var total = blocks.reduce(0) { sum, block in sum + block.count + 2 }
        
        if total > maximumCharacters {
            // Shrink tool outputs and inputs first so prompts, added context,
            // and assistant messages stay intact as long as possible.
            for index in working.indices where total > maximumCharacters {
                guard let shrunk = shrinkToolPayload(working[index]) else { continue }
                
                let oldBlock = blocks[index]
                let newBlock = format(shrunk, endedToolIDs: endedToolIDs)
                
                working[index] = shrunk
                blocks[index] = newBlock
                total += newBlock.count - oldBlock.count
            }
        }
        
        let full = blocks.joined(separator: "\n\n")
        
        guard full.count > maximumCharacters else { return full }
        
        let hasLeadingSummary: Bool
        if case .summary = working.first { hasLeadingSummary = true } else { hasLeadingSummary = false }
        
        let prefix = hasLeadingSummary ? [blocks[0]] : []
        let tailBlocks = hasLeadingSummary ? Array(blocks.dropFirst()) : blocks
        var kept: [String] = []
        var used = prefix.reduce(0) { sum, block in sum + block.count + 2 }
        var omitted = 0
        
        for (offset, block) in tailBlocks.reversed().enumerated() {
            let needed = block.count + 2
            
            if used + needed <= maximumCharacters || kept.isEmpty {
                kept.append(block)
                used += needed
            } else {
                omitted = tailBlocks.count - offset
                break
            }
        }
        
        kept.reverse()
        
        var parts = prefix
        
        if omitted > 0 { parts.append("[earlier entries omitted: \(omitted)]") }
        
        parts += kept
        
        return parts.joined(separator: "\n\n")
    }
    
    // MARK: - Private
    private static func format(_ entry: SessionJournalEntry, endedToolIDs: Set<String>) -> String {
        switch entry {
        case let .summary(text):
            return "[previous summary]\n\(text)"
        
        case let .turnStart(prompt, attachments):
            if attachments.isEmpty { return "[user]\n\(prompt)" }
            
            let list = attachments.map { item in "\(item.path) (\(item.kind))" }.joined(separator: ", ")
            
            return "[user]\n\(prompt)\n[attachments: \(list)]"
        
        case let .message(text):
            return "[assistant]\n\(text)"
        
        case let .toolStart(id, name, command, input, subagent):
            let actor = subagent ? "subagent tool_start" : "tool_start"
            let detail = command.map { command in "command=\(command)" }
                ?? input.map { input in "input=\(input)" }
                ?? ""
            let suffix = endedToolIDs.contains(id) ? "" : " [unended: outcome unknown]"
            
            return "[\(actor) \(name)#\(id)] \(detail)\(suffix)".trimmingCharacters(in: .whitespaces)
        
        case let .toolEnd(id, name, status, output):
            return "[tool_end \(name)#\(id) \(status)]\n\(output)"
        
        case let .contextAdded(id, name, text):
            return "[context_added \(name)#\(id)]\n\(text)"
        
        case let .turnEnd(text):
            return "[turn_end]\n\(text)"
        
        case let .turnFailed(error):
            return "[turn_failed]\n\(error)"
        
        case .compacted:
            return "[backend_compacted]"
        }
    }
    
    private static func encodeLine(_ entry: SessionJournalEntry) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        
        var data = try encoder.encode(entry)
        data.append(0x0A)
        
        return data
    }
    
    private static func shrinkToolPayload(_ entry: SessionJournalEntry) -> SessionJournalEntry? {
        switch entry {
        case let .toolEnd(id, name, status, output) where output != "[trimmed]" && !output.isEmpty:
            return .toolEnd(id: id, name: name, status: status, output: "[trimmed]")
        
        case let .toolStart(id, name, command, input, subagent) where input != nil:
            return .toolStart(id: id, name: name, command: command, input: nil, subagent: subagent)
        
        default:
            return nil
        }
    }
    
    private func trim(_ name: SessionName) throws {
        var entries = read(name)
        
        guard !entries.isEmpty else { return }
        
        let targetBytes = max(1, (maximumBytes * 3) / 4)
        var encoded = try entries.map(Self.encodeLine)
        var total = encoded.reduce(0) { sum, line in sum + line.count }
        
        // Shrink tool outputs and inputs from oldest entries first so prompts,
        // added context, and answers survive trimming longest.
        for index in entries.indices where total > targetBytes {
            guard let shrunk = Self.shrinkToolPayload(entries[index]) else { continue }
            
            let replacement = try Self.encodeLine(shrunk)
            total += replacement.count - encoded[index].count
            entries[index] = shrunk
            encoded[index] = replacement
        }
        
        let hasLeadingSummary: Bool
        if case .summary = entries.first { hasLeadingSummary = true } else { hasLeadingSummary = false }
        
        var prefix = Data()
        var tail = encoded
        
        if hasLeadingSummary, let first = encoded.first, first.count < targetBytes {
            prefix = first
            tail = Array(encoded.dropFirst())
        }
        
        var kept: [Data] = []
        var keptBytes = prefix.count
        
        for line in tail.reversed() {
            if keptBytes + line.count <= targetBytes || kept.isEmpty {
                kept.append(line)
                keptBytes += line.count
            } else {
                break
            }
        }
        
        kept.reverse()
        
        var output = prefix
        
        for line in kept { output.append(line) }
        
        try writeAtomically(output, to: file(of: name))
    }
    
    private func createParentDirectory(of file: URL) throws {
        let parent = file.deletingLastPathComponent()
        
        try FileManager.default.createDirectory(
            at: parent,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: Self.directoryMode]
        )
    }
    
    private func appendLine(_ line: Data, to url: URL) throws {
        let fd = open(url.path, O_CREAT | O_RDWR | O_APPEND, Self.fileMode)
        
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        
        defer { close(fd) }
        
        var payload = Data()
        
        // Separate from a half-written line left by a prior crash.
        var info = stat()
        
        if fstat(fd, &info) == 0, info.st_size > 0 {
            var lastByte: UInt8 = 0
            
            if pread(fd, &lastByte, 1, info.st_size - 1) == 1, lastByte != 0x0A {
                payload.append(0x0A)
            }
        }
        
        payload.append(line)
        try writeAll(payload, to: fd)
    }
    
    private func writeAtomically(_ data: Data, to url: URL) throws {
        let temporary = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_CREAT | O_WRONLY | O_TRUNC | O_EXCL, Self.fileMode)
        
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        
        do {
            try writeAll(data, to: fd)
            close(fd)
        } catch {
            close(fd)
            try? FileManager.default.removeItem(at: temporary)
            
            throw error
        }
        
        if rename(temporary.path, url.path) != 0 {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            try? FileManager.default.removeItem(at: temporary)
            
            throw POSIXError(code)
        }
    }
    
    private func writeAll(_ data: Data, to fd: Int32) throws {
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            
            var written = 0
            
            while written < raw.count {
                let step = write(fd, base.advanced(by: written), raw.count - written)
                
                if step < 0 {
                    if errno == EINTR { continue }
                    
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                
                written += step
            }
        }
    }
    
    private func fileSize(of url: URL) -> Int {
        var info = stat()
        
        guard stat(url.path, &info) == 0 else { return 0 }
        
        return Int(info.st_size)
    }
    
    private func removeEmptyDirectories(above file: URL) {
        let stop = root.standardizedFileURL.path
        var parent = file.deletingLastPathComponent().standardizedFileURL
        
        while parent.path == stop || parent.path.hasPrefix(stop + "/") {
            guard (try? FileManager.default.contentsOfDirectory(atPath: parent.path))?.isEmpty == true else { return }
            
            try? FileManager.default.removeItem(at: parent)
            
            if parent.path == stop { return }
            
            parent = parent.deletingLastPathComponent().standardizedFileURL
        }
    }
}
