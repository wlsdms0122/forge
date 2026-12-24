//
//  CodexEventStream.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

enum CodexEventStream {
    final class Reader: @unchecked Sendable {
        typealias CompletedToolHandler = @Sendable (_ sequence: Int, _ event: ToolEvent) -> Void
        
        // MARK: - Property
        private let lock = NSLock()
        private let completedToolHandler: CompletedToolHandler?
        
        private var threadIdentifier: String?
        private var finalText = ""
        private var toolEvents: [ToolEvent] = []
        private var usage: AgentUsage?
        private var failure: String?
        private var sawThreadStarted = false
        private var sawAgentMessage = false
        private var sawTurnCompleted = false
        private var malformedLineCount = 0
        private var indexByIdentifier: [String: Int] = [:]
        private var emittedIdentifiers = Set<String>()
        
        // MARK: - Initializer
        init(completedToolHandler: CompletedToolHandler? = nil) {
            self.completedToolHandler = completedToolHandler
        }
        
        // MARK: - Public
        func feed(frame: Data, at date: Date) {
            guard let line = String(data: frame, encoding: .utf8) else {
                lock.lock()
                malformedLineCount += 1
                lock.unlock()
                
                return
            }
            
            feed(line: line, at: date)
        }
        
        func feed(line: String, at date: Date) {
            let line = line.trimmingCharacters(in: .whitespaces)
            
            guard !line.isEmpty else { return }
            
            guard
                let data = line.data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let type = object["type"] as? String
            else {
                lock.lock()
                malformedLineCount += 1
                lock.unlock()
                
                return
            }
            
            var completedTool: (Int, ToolEvent)?
            
            lock.lock()
            
            switch type {
            case "thread.started":
                sawThreadStarted = true
                threadIdentifier = object["thread_id"] as? String
            
            case "item.started", "item.updated", "item.completed":
                if let item = object["item"] as? [String: Any] {
                    completedTool = consume(item: item, event: type, at: date)
                }
            
            case "turn.completed":
                sawTurnCompleted = true
                
                if let rawUsage = object["usage"] as? [String: Any] {
                    let parsed = Self.usage(rawUsage.compactMapValues(Self.integer))
                    usage = parsed.isEmpty ? nil : parsed
                }
            
            case "turn.failed", "error":
                failure = Self.errorText(object)
            
            default:
                break
            }
            
            lock.unlock()
            
            if let completedTool {
                completedToolHandler?(completedTool.0, completedTool.1)
            }
        }
        
        func snapshot() -> CodexEventStreamResult {
            lock.lock()
            
            defer { lock.unlock() }
            
            return CodexEventStreamResult(
                threadIdentifier: threadIdentifier,
                finalText: finalText,
                toolEvents: toolEvents,
                usage: usage,
                failure: failure,
                sawThreadStarted: sawThreadStarted,
                sawAgentMessage: sawAgentMessage,
                sawTurnCompleted: sawTurnCompleted,
                malformedLineCount: malformedLineCount
            )
        }
        
        // MARK: - Private
        private static func isTool(_ type: String, item: [String: Any]) -> Bool {
            switch type {
            case "command_execution", "file_change", "mcp_tool_call", "web_search", "collab_tool_call",
                "dynamic_tool_call", "dynamicToolCall", "tool_call":
                return true
            
            case "sub_agent_activity":
                // The others are calls that reached a subagent; this is one that ended by itself.
                return item["kind"] as? String != "completed"
            
            default:
                return false
            }
        }
        
        // The tool of `allowed` an item goes under.
        private static func kind(_ type: String, item: [String: Any]) -> ToolKind? {
            switch type {
            case "command_execution":
                return .command
            
            case "file_change":
                return .filesWrite
            
            case "mcp_tool_call":
                return .modelContextProtocol
            
            case "web_search":
                return .web
            
            case "collab_tool_call", "sub_agent_activity":
                return .delegate
            
            case "tool_call" where item["tool"] as? String == "local_shell":
                return .command
            
            case "tool_call" where item["tool"] as? String == "view_image":
                return .filesRead
            
            default:
                return nil
            }
        }
        
        private static func toolName(_ type: String, item: [String: Any]) -> String {
            switch type {
            case "command_execution":
                return "Bash"
            
            case "file_change":
                return "apply_patch"
            
            case "mcp_tool_call":
                let server = item["server"] as? String ?? "mcp"
                let tool = item["tool"] as? String ?? item["name"] as? String ?? "tool"
                
                return "mcp__\(server)__\(tool)"
            
            case "web_search":
                return "WebSearch"
            
            case "collab_tool_call":
                return item["tool"] as? String ?? "Agent"
            
            case "tool_call":
                return item["tool"] as? String ?? type
            
            case "dynamic_tool_call", "dynamicToolCall":
                return item["tool"] as? String ?? item["name"] as? String ?? "dynamic_tool"
            
            default:
                return type
            }
        }
        
        private static func input(_ type: String, item: [String: Any]) -> String? {
            // Codex tells of this call by its name alone.
            guard type != "tool_call" else { return nil }
            
            if type == "command_execution", let command = item["command"] as? String {
                return Self.json(["command": command])
            }
            
            if type == "web_search", let query = item["query"] as? String {
                return Self.json(["query": query])
            }
            
            if let arguments = item["arguments"] { return Self.jsonValue(arguments) }
            if let changes = item["changes"] { return Self.jsonValue(changes) }
            
            return Self.json(item)
        }
        
        private static func result(_ item: [String: Any]) -> String {
            for key in [
                "aggregated_output", "output", "result", "results", "error", "content_items",
                "contentItems", "success"
            ] {
                if let value = item[key] as? String { return value }
                if let value = item[key] { return jsonValue(value) ?? String(describing: value) }
            }
            
            return ""
        }
        
        private static func errorText(_ object: [String: Any]) -> String {
            if let message = object["message"] as? String { return message }
            
            if let error = object["error"] as? [String: Any] {
                return error["message"] as? String ?? json(error) ?? "codex turn failed"
            }
            
            return json(object) ?? "codex turn failed"
        }
        
        // Codex counts the cache it reads inside `input_tokens`.
        private static func usage(_ values: [String: Int]) -> AgentUsage {
            let cacheRead = values["cached_input_tokens"]
            
            return AgentUsage(
                inputTokens: values["input_tokens"].map { input in max(0, input - (cacheRead ?? 0)) },
                outputTokens: values["output_tokens"],
                cacheWriteTokens: values["cache_write_input_tokens"],
                cacheReadTokens: cacheRead,
                reasoningOutputTokens: values["reasoning_output_tokens"]
            )
        }
        
        private static func integer(_ value: Any) -> Int? {
            if let value = value as? Int { return value }
            if let value = value as? NSNumber { return value.intValue }
            
            return nil
        }
        
        private static func json(_ value: [String: Any]) -> String? { jsonValue(value) }
        
        private static func jsonValue(_ value: Any) -> String? {
            guard
                JSONSerialization.isValidJSONObject(value),
                let data = try? JSONSerialization.data(
                    withJSONObject: value,
                    options: [.sortedKeys]
                )
            else {
                return nil
            }
            
            return String(data: data, encoding: .utf8)
        }
        
        private func consume(
            item: [String: Any],
            event: String,
            at date: Date
        ) -> (Int, ToolEvent)? {
            let itemType = item["type"] as? String ?? ""
            
            if itemType == "agent_message", event == "item.completed" {
                sawAgentMessage = true
                
                if let text = item["text"] as? String { finalText = text }
                
                return nil
            }
            
            guard Self.isTool(itemType, item: item) else { return nil }
            
            let identifier = item["id"] as? String ?? UUID().uuidString
            let index: Int
            
            if let existing = indexByIdentifier[identifier] {
                index = existing
            } else {
                toolEvents.append(ToolEvent(id: identifier, startedAt: date, kind: Self.kind(itemType, item: item)))
                index = toolEvents.count - 1
                indexByIdentifier[identifier] = index
            }
            
            // An item tells more of its call as it goes: a search has its
            // query only once it is over.
            toolEvents[index].name = Self.toolName(itemType, item: item)
            toolEvents[index].input = Self.input(itemType, item: item)
            toolEvents[index].command = itemType == "command_execution" ? item["command"] as? String : nil
            
            if event == "item.completed" {
                toolEvents[index].completedAt = date
                toolEvents[index].result = Self.result(item)
                
                let status = item["status"] as? String
                let exitCode = Self.integer(item["exit_code"] as Any)
                toolEvents[index].isError = status == "failed"
                    || (exitCode.map { exitCode in exitCode != 0 } ?? false)
                
                if emittedIdentifiers.insert(identifier).inserted {
                    return (index, toolEvents[index])
                }
            }
            
            return nil
        }
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Public
    static func parse(_ stream: String) -> CodexEventStreamResult {
        let reader = Reader()
        let date = Date()
        
        for line in Lines.nonEmpty(stream) { reader.feed(line: String(line), at: date) }
        
        var result = reader.snapshot()
        
        for index in result.toolEvents.indices {
            result.toolEvents[index].startedAt = nil
            result.toolEvents[index].completedAt = nil
        }
        
        return result
    }
    
    // MARK: - Private
}
