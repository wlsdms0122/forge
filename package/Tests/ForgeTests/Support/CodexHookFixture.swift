//
//  CodexHookFixture.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation

/// A thread of codex 0.179.0 as its hooks and its rollout tell of it: the
/// inputs its hooks were handed and the lines it wrote, with the folders and
/// the thread left to the test.
struct CodexHookFixture {
    // MARK: - Property
    /// The name codex gives a call made inside its `exec` tool.
    static let nestedID = "exec-0eeaca34-7647-488d-aa15-3eac085665dc"
    static let patch = "*** Begin Patch\n*** Add File: made.txt\n+x\n*** End Patch"
    
    let rollout: URL
    
    // MARK: - Initializer
    init(_ thread: String = "01a2a829-6f12-73e2-81da-9e9d54195d08") throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("codex-hook-\(UUID().uuidString)")
        
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        
        rollout = directory.appendingPathComponent("rollout-2026-12-24T22-06-57-\(thread).jsonl")
        
        try #"{"timestamp":"2026-12-24T13:06:57.302Z","type":"session_meta","payload":{"originator":"codex_exec"}}"#
            .appending("\n")
            .write(to: rollout, atomically: true, encoding: .utf8)
    }
    
    // MARK: - Public
    func start(
        _ id: String,
        tool: String = "Bash",
        input: JSONValue = ["command": "echo hi"],
        isSubagents: Bool = false
    ) -> JSONValue {
        payload("PreToolUse", id, tool: tool, input: input, response: nil, isSubagents: isSubagents)
    }
    
    func end(
        _ id: String,
        tool: String = "Bash",
        input: JSONValue = ["command": "echo hi"],
        response: JSONValue = "hi\n",
        isSubagents: Bool = false
    ) -> JSONValue {
        payload("PostToolUse", id, tool: tool, input: input, response: response, isSubagents: isSubagents)
    }
    
    /// What the rollout takes as a command ends.
    func writeCommand(_ id: String, status: String = "completed", exitCode: Int = 0, output: String = "hi\n") throws {
        try write(
            [
                "type": "CommandExecution", "id": .string(id), "process_id": "18918",
                "command": ["/bin/zsh", "-lc", "echo hi"], "source": "unified_exec_startup",
                "status": .string(status), "aggregated_output": .string(output), "exit_code": .int(exitCode)
            ]
        )
    }
    
    /// What the rollout takes as any other tool ends.
    func write(_ item: JSONValue) throws {
        try write("event_msg", ["type": "item_completed", "item": item])
    }
    
    /// What the rollout takes as the agent is given the call's result.
    func writeAnswer(_ id: String, _ output: JSONValue, type: String = "function_call_output") throws {
        try write("response_item", ["type": .string(type), "call_id": .string(id), "output": output])
    }
    
    func remove() {
        try? FileManager.default.removeItem(at: rollout.deletingLastPathComponent())
    }
    
    // MARK: - Private
    private func write(_ type: String, _ payload: JSONValue) throws {
        let line: JSONValue = ["timestamp": "2026-12-24T13:06:58.000Z", "type": .string(type), "payload": payload]
        let handle = try FileHandle(forWritingTo: rollout)
        
        defer { try? handle.close() }
        
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((line.text() + "\n").utf8))
    }
    
    private func payload(
        _ event: String,
        _ id: String,
        tool: String,
        input: JSONValue,
        response: JSONValue?,
        isSubagents: Bool
    ) -> JSONValue {
        var payload: [String: JSONValue] = [
            "session_id": "01a2a829-6f12-73e2-81da-9e9d54195d08",
            "turn_id": "01a2a829-7002-7bf1-8e04-fdcb540d10dd",
            "transcript_path": .string(rollout.path),
            "cwd": "/work",
            "hook_event_name": .string(event),
            "model": "gpt-5.5",
            "permission_mode": "bypassPermissions",
            "tool_name": .string(tool),
            "tool_input": input,
            "tool_use_id": .string(id)
        ]
        
        if let response { payload["tool_response"] = response }
        
        if isSubagents {
            payload["agent_id"] = "01a2a829-7136-74a2-997b-1a04558467c5"
            payload["agent_type"] = "default"
        }
        
        return .object(payload)
    }
}
