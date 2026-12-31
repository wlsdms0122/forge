//
//  StreamJSON.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

enum StreamJSON {
    final class Reader: @unchecked Sendable {
        // MARK: - Property
        private let lock = NSLock()
        
        // The last `result`. A turn has another once work it left in the
        // background is over.
        private var answer: String?
        // What the agent last said since the last answer.
        private var lastAssistantText = ""
        private var toolEvents: [ToolEvent] = []
        private var usage: StreamUsage?
        private var usageSinceLastResult: StreamUsage?
        private var byID: [String: Int] = [:]
        private var malformedLineCount = 0
        private var contextTokens: Int?
        private var sawCompaction = false
        private var sawReset = false
        private var sessionID: String?
        private var quota: QuotaSnapshot?
        
        private let onEvent: AgentInvocation.EventHandler?
        private let onQuota: (@Sendable (QuotaSnapshot) -> Void)?
        
        // MARK: - Initializer
        init(
            onEvent: AgentInvocation.EventHandler? = nil,
            onQuota: (@Sendable (QuotaSnapshot) -> Void)? = nil
        ) {
            self.onEvent = onEvent
            self.onQuota = onQuota
        }
        
        // MARK: - Public
        func feed(frame: Data, at now: Date) {
            guard let raw = String(data: frame, encoding: .utf8) else {
                lock.lock()
                malformedLineCount += 1
                lock.unlock()
                
                return
            }
            
            feed(line: raw, at: now)
        }
        
        func feed(line raw: String, at now: Date) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            
            guard !line.isEmpty else { return }
            
            guard
                let data = line.data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                lock.lock()
                malformedLineCount += 1
                lock.unlock()
                
                return
            }
            
            lock.lock()
            
            defer { lock.unlock() }
            
            switch object["type"] as? String {
            case "result":
                let result = object["result"] as? String ?? ""
                
                // An answer claude wrote no message of.
                if !result.isEmpty, result != lastAssistantText { onEvent?(.message(result)) }
                
                answer = result.isEmpty ? lastAssistantText : result
                lastAssistantText = ""
                sessionID = object["session_id"] as? String
                
                if let rawUsage = object["usage"] as? [String: Any] {
                    usage = StreamUsage(
                        inputTokens: rawUsage["input_tokens"] as? Int,
                        outputTokens: rawUsage["output_tokens"] as? Int,
                        cacheCreationInputTokens:
                            rawUsage["cache_creation_input_tokens"] as? Int,
                        cacheReadInputTokens: rawUsage["cache_read_input_tokens"] as? Int
                    )
                    
                    // A message is written before its answer is counted, and
                    // the result counts the last request whole.
                    let requests = rawUsage["iterations"] as? [[String: Any]] ?? []
                    
                    if contextTokens != nil,
                        let last = requests.last(where: { request in request["type"] as? String == "message" }),
                        let size = Self.size(after: last) {
                        contextTokens = size
                    }
                }
                
                // `usage` leaves out what a subagent's requests and a compaction
                // cost; the count by model since the last result carries them.
                let models = object["model_usage_since_last_result"] as? [String: [String: Any]] ?? [:]
                
                for counts in models.values {
                    var sum = usageSinceLastResult ?? StreamUsage()
                    
                    sum.inputTokens = (sum.inputTokens ?? 0) + (counts["inputTokens"] as? Int ?? 0)
                    sum.outputTokens = (sum.outputTokens ?? 0) + (counts["outputTokens"] as? Int ?? 0)
                    sum.cacheCreationInputTokens = (sum.cacheCreationInputTokens ?? 0)
                        + (counts["cacheCreationInputTokens"] as? Int ?? 0)
                    sum.cacheReadInputTokens = (sum.cacheReadInputTokens ?? 0)
                        + (counts["cacheReadInputTokens"] as? Int ?? 0)
                    usageSinceLastResult = sum
                }
            
            case "system":
                // What the requests before the cut read in is not the size of
                // the conversation after it.
                if object["subtype"] as? String == "compact_boundary" {
                    sawCompaction = true
                    contextTokens = nil
                }
            
            case "conversation_reset":
                sawReset = true
                contextTokens = nil
            
            case "rate_limit_event":
                if let snapshot = Self.rateLimit(from: object, fallback: now) {
                    quota = quota?.merging(snapshot) ?? snapshot
                    onQuota?(snapshot)
                }
            
            case "assistant":
                let message = object["message"] as? [String: Any] ?? [:]
                let content = message["content"] as? [[String: Any]] ?? []
                let isSubagents = object["parent_tool_use_id"] as? String != nil
                var text = ""
                
                // A subagent's request reads its own conversation, and a message
                // claude wrote without a request read nothing.
                if !isSubagents, let usage = message["usage"] as? [String: Any],
                    let size = Self.size(after: usage) {
                    contextTokens = size
                }
                
                for block in content {
                    let blockType = block["type"] as? String
                    
                    if blockType == "text", let written = block["text"] as? String {
                        text += written
                    } else if blockType == "tool_use" {
                        if !isSubagents { say(text) }
                        
                        text = ""
                        
                        let inputJSON: String? = {
                            guard let input = block["input"] else { return nil }
                            
                            if
                                let data = try? JSONSerialization.data(
                                    withJSONObject: input,
                                    options: [.sortedKeys]
                                ),
                                let text = String(data: data, encoding: .utf8)
                            {
                                return text
                            }
                            
                            return String(describing: input)
                        }()
                        
                        var event = ToolEvent(
                            id: block["id"] as? String,
                            name: block["name"] as? String,
                            input: inputJSON
                        )
                        event.startedAt = now
                        event.isSubagents = isSubagents
                        
                        if let id = event.id, let name = event.name {
                            let input = block["input"].flatMap { input in try? JSONValue(jsonObject: input) }
                            
                            event.command = ClaudeTranslator.toolUse(id: id, name: name, input: input ?? .null).command
                        }
                        
                        toolEvents.append(event)
                        
                        if let id = event.id { byID[id] = toolEvents.count - 1 }
                        
                        onEvent?(.toolStarted(ToolUse(event)))
                    }
                }
                
                if !isSubagents { say(text) }
            
            case "user":
                let message = object["message"] as? [String: Any] ?? [:]
                let content = message["content"] as? [[String: Any]] ?? []
                
                for block in content where (block["type"] as? String) == "tool_result" {
                    guard
                        let toolUseID = block["tool_use_id"] as? String,
                        let index = byID[toolUseID]
                    else {
                        continue
                    }
                    
                    let text: String
                    
                    if let array = block["content"] as? [[String: Any]] {
                        text = array.compactMap { item -> String? in
                            guard (item["type"] as? String) == "text" else { return nil }
                            
                            return item["text"] as? String
                        }
                        .joined()
                    } else if let string = block["content"] as? String {
                        text = string
                    } else if let value = block["content"] {
                        text = String(describing: value)
                    } else {
                        text = ""
                    }
                    
                    toolEvents[index].result = text
                    toolEvents[index].isError = (block["is_error"] as? Bool) ?? false
                    toolEvents[index].completedAt = now
                    
                    onEvent?(.toolEnded(ToolUse(toolEvents[index]), ToolOutcome(toolEvents[index])))
                }
            
            default:
                return
            }
        }
        
        func snapshot() -> StreamParseResult {
            lock.lock()
            
            defer { lock.unlock() }
            
            return StreamParseResult(
                finalText: answer ?? lastAssistantText,
                toolEvents: toolEvents.map { event in event.settled() },
                usage: usageSinceLastResult ?? usage,
                malformedLineCount: malformedLineCount,
                sawTerminalResult: answer != nil,
                contextTokens: contextTokens,
                sawCompaction: sawCompaction,
                sawReset: sawReset,
                sessionID: sessionID,
                quota: quota
            )
        }
        
        // MARK: - Private
        private static func rateLimit(from object: [String: Any], fallback: Date) -> QuotaSnapshot? {
            guard let info = object["rate_limit_info"] as? [String: Any] else { return nil }
            
            let observedAt = (object["written_at"] as? String).flatMap(ISO8601.parse) ?? fallback
            let status = (info["status"] as? String).flatMap { text in text.isEmpty ? nil : text }
            let rateLimitWindow = (info["rateLimitType"] as? String)
                .map(QuotaWindow.normalize)
                .flatMap { text in text.isEmpty ? nil : text }
            var windowsByName: [String: QuotaWindowEntry] = [:]
            
            if let unified = info["unifiedWindows"] as? [String: [String: Any]] {
                for (rawName, entry) in unified {
                    let window = QuotaWindow.normalize(rawName)
                    guard !window.isEmpty else { continue }
                    
                    let rawEntryStatus = (entry["status"] as? String).flatMap { text in text.isEmpty ? nil : text }
                    let entryStatus = rawEntryStatus ?? (window == rateLimitWindow ? status : nil)
                    let remaining = remainingFraction(utilization: entry["utilization"], status: entryStatus)
                    let resetsAt = resetDate(from: entry["resetsAt"] ?? entry["resets_at"])
                    let native: [String: JSONValue] = entryStatus.map { value in ["status": .string(value)] } ?? [:]
                    
                    windowsByName[window] = QuotaWindowEntry(
                        window: window,
                        remaining: remaining,
                        resetsAt: resetsAt,
                        observedAt: observedAt,
                        native: native
                    )
                }
            }
            
            if let window = rateLimitWindow, windowsByName[window] == nil {
                let remaining = remainingFraction(utilization: info["utilization"], status: status)
                let resetsAt = resetDate(from: info["resetsAt"] ?? info["resets_at"])
                let native: [String: JSONValue] = status.map { value in ["status": .string(value)] } ?? [:]
                
                windowsByName[window] = QuotaWindowEntry(
                    window: window,
                    remaining: remaining,
                    resetsAt: resetsAt,
                    observedAt: observedAt,
                    native: native
                )
            }
            
            let windows = windowsByName.values.sorted { left, right in QuotaWindow.isShorter(left.window, right.window) }
            
            guard !windows.isEmpty else { return nil }
            
            return QuotaSnapshot(
                observedAt: observedAt,
                groups: [QuotaGroup(name: nil, windows: windows)]
            )
        }
        
        private static func remainingFraction(utilization raw: Any?, status: String?) -> Double? {
            if let utilization = numericDouble(raw) {
                let remaining = min(max(1.0 - utilization, 0.0), 1.0)
                
                return (remaining * 1_000_000).rounded() / 1_000_000
            }
            
            return status == "rejected" ? 0.0 : nil
        }
        
        private static func resetDate(from raw: Any?) -> Date? {
            if let seconds = numericDouble(raw) { return Date(timeIntervalSince1970: seconds) }
            if let text = raw as? String { return ISO8601.parse(text) }
            
            return nil
        }
        
        private static func numericDouble(_ raw: Any?) -> Double? {
            guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
                return nil
            }
            
            let value = number.doubleValue
            
            return value.isFinite ? value : nil
        }
        /// A request reads the whole conversation in, cached or not, and the
        /// next one reads its answer too. One that read nothing has no size.
        private static func size(after usage: [String: Any]) -> Int? {
            let read = (usage["input_tokens"] as? Int ?? 0)
                + (usage["cache_creation_input_tokens"] as? Int ?? 0)
                + (usage["cache_read_input_tokens"] as? Int ?? 0)
            
            return read > 0 ? read + (usage["output_tokens"] as? Int ?? 0) : nil
        }
        
        private func say(_ text: String) {
            guard !text.isEmpty else { return }
            
            lastAssistantText = text
            onEvent?(.message(text))
        }
    }
    
    static func parse(_ raw: String) -> StreamParseResult {
        let reader = Reader()
        let now = Date()
        
        for line in Lines.nonEmpty(raw) {
            reader.feed(line: String(line), at: now)
        }
        
        var result = reader.snapshot()
        
        for index in result.toolEvents.indices {
            result.toolEvents[index].startedAt = nil
            result.toolEvents[index].completedAt = nil
        }
        
        return result
    }
}
