//
//  CodexRolloutReader.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// The tool calls a thread's rollout tells of from the moment the reader
/// opened on it. Codex writes an `item_completed` as a tool ends, before its
/// end hook runs, and the call's output as the agent is given it.
struct CodexRolloutReader {
    // MARK: - Property
    private static let newline = UInt8(ascii: "\n")
    
    private(set) var records: [String: CodexCallRecord] = [:]
    
    private let file: URL
    /// Where the first line not read yet starts.
    private var offset: UInt64
    
    // MARK: - Initializer
    init(file: URL) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        
        self.file = file
        self.offset = (attributes?[.size] as? NSNumber)?.uint64Value ?? 0
    }
    
    // MARK: - Public
    /// Takes in the lines written since the last read.
    mutating func read() {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return }
        
        defer { try? handle.close() }
        
        guard
            (try? handle.seek(toOffset: offset)) != nil,
            let data = try? handle.readToEnd(),
            let end = data.lastIndex(of: Self.newline)
        else {
            return
        }
        
        offset += UInt64(data.distance(from: data.startIndex, to: end)) + 1
        
        for line in data[..<end].split(separator: Self.newline) { take(line) }
    }
    
    // MARK: - Private
    private mutating func take(_ line: Data) {
        guard
            let event = try? JSONDecoder().decode(JSONValue.self, from: line),
            let payload = event["payload"],
            let type = payload["type"]?.stringValue
        else {
            return
        }
        
        if type == "item_completed", let item = payload["item"], let id = item["id"]?.stringValue {
            records[id, default: CodexCallRecord()].outcome = ToolOutcome(status: status(of: item), output: output(of: item))
        }
        
        if type.hasSuffix("_output"), let id = payload["call_id"]?.stringValue, let output = payload["output"] {
            records[id, default: CodexCallRecord()].answer = output.stringValue ?? (try? output.text())
        }
    }
    
    /// An item without a status, as of an image looked at, is of a tool that ran.
    private func status(of item: JSONValue) -> ToolStatus {
        let isCompleted = item["status"]?.stringValue.map { status in status == "completed" } ?? true
        let isZero = item["exit_code"]?.intValue.map { code in code == 0 } ?? true
        
        return isCompleted && isZero ? .succeeded : .failed
    }
    
    /// What a command or a patch printed, or what any other tool returned.
    private func output(of item: JSONValue) -> String {
        let printed = ["aggregated_output", "stdout", "stderr"].compactMap { key in item[key]?.stringValue }
        
        guard printed.isEmpty else { return printed.joined() }
        
        let returned = item["result"] ?? item["error"]?["message"]
        
        return returned.flatMap { value in value.stringValue ?? (try? value.text()) } ?? ""
    }
}
