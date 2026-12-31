//
//  AntigravityStreamReader.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Reads the lines `agy` writes of a turn as it runs, one step of the
/// conversation or a part of one each.
final class AntigravityStreamReader: @unchecked Sendable {
    // MARK: - Property
    private let lock = NSLock()
    private let tellsCalls: Bool
    private let onEvent: AgentInvocation.EventHandler?
    
    private var result = AntigravityStreamResult()
    /// The text so far of each answer that is still being written, by its step.
    private var texts: [Int: String] = [:]
    /// Where the call of each step is among the events.
    private var indexByStep: [Int: Int] = [:]
    
    // MARK: - Initializer
    /// Where the hooks tell of the calls, the reader keeps them and tells of none.
    init(tellsCalls: Bool = true, onEvent: AgentInvocation.EventHandler? = nil) {
        self.tellsCalls = tellsCalls
        self.onEvent = onEvent
    }
    
    // MARK: - Public
    func feed(frame: Data, at date: Date) {
        guard !frame.allSatisfy({ byte in byte == 0x20 || byte == 0x0D }) else { return }
        
        for event in consume(frame, at: date) { onEvent?(event) }
    }
    
    func snapshot() -> AntigravityStreamResult {
        lock.withLock {
            var result = result
            result.toolEvents = result.toolEvents.map { event in event.settled() }
            
            return result
        }
    }
    
    // MARK: - Private
    /// `agy` counts the cache it reads apart from `input_tokens`, and what the
    /// model thought inside `output_tokens`.
    private static func usage(_ value: JSONValue?) -> AgentUsage? {
        let usage = AgentUsage(
            inputTokens: value?["input_tokens"]?.intValue,
            outputTokens: value?["output_tokens"]?.intValue,
            cacheReadTokens: value?["cache_read_tokens"]?.intValue,
            reasoningOutputTokens: value?["thinking_tokens"]?.intValue
        )
        
        return usage.isEmpty ? nil : usage
    }
    
    private func consume(_ frame: Data, at date: Date) -> [AgentTurnEvent] {
        lock.lock()
        
        defer { lock.unlock() }
        
        guard
            let line = try? JSONDecoder().decode(JSONValue.self, from: frame),
            let event = line["event"]?.stringValue
        else {
            result.malformedLineCount += 1
            
            return []
        }
        
        switch event {
        case "init":
            result.conversationIdentifier = line["conversation_id"]?.stringValue
            
            return []
        
        case "step_update":
            return line["step_update"].map { step in consume(step: step, at: date) } ?? []
        
        case "result":
            result.sawResult = true
            
            if line["result"]?["status"]?.stringValue != "SUCCESS" {
                result.failure = line["result"]?["error"]?.stringValue ?? "agy says nothing of why"
            }
            
            return []
        
        default:
            return []
        }
    }
    
    private func consume(step: JSONValue, at date: Date) -> [AgentTurnEvent] {
        guard let index = step["step_index"]?.intValue else { return [] }
        
        let isOver = step["state"]?.stringValue != "ACTIVE"
        let usage = Self.usage(step["usage"])
        
        if let usage { result.usage = result.usage?.adding(usage) ?? usage }
        
        switch step["step_type"]?.stringValue {
        case "agent_response":
            return consume(answer: step["text_delta"]?.stringValue ?? "", of: index, isOver: isOver, usage: usage)
        
        case "checkpoint":
            // A compaction reads the whole conversation. A checkpoint that read
            // less than what is known to be there is of something else.
            let read = (usage?.inputTokens ?? 0) + (usage?.cacheReadTokens ?? 0)
            
            guard isOver, read >= result.contextTokens ?? 0 else { return [] }
            
            result.sawCompaction = true
            result.contextTokens = nil
            
            return []
        
        default:
            guard let name = step["tool_name"]?.stringValue else { return [] }
            
            let events = consume(call: step, named: name, of: index, isOver: isOver, at: date)
            
            return tellsCalls ? events : []
        }
    }
    
    private func consume(answer delta: String, of step: Int, isOver: Bool, usage: AgentUsage?) -> [AgentTurnEvent] {
        let text = (texts[step] ?? "") + delta
        
        guard isOver else {
            texts[step] = text
            
            return []
        }
        
        texts[step] = nil
        
        if let usage {
            result.contextTokens = (usage.inputTokens ?? 0) + (usage.cacheReadTokens ?? 0) + (usage.outputTokens ?? 0)
        }
        
        // The stream ends every answer with a line end of its own.
        result.finalText = text.hasSuffix("\n") ? String(text.dropLast()) : text
        
        return result.finalText.isEmpty ? [] : [.message(result.finalText)]
    }
    
    private func consume(
        call step: JSONValue,
        named name: String,
        of index: Int,
        isOver: Bool,
        at date: Date
    ) -> [AgentTurnEvent] {
        let information = step["tool_info"]
        let input = information?["parameters"] ?? step["subagent_info"] ?? .null
        var events: [AgentTurnEvent] = []
        let position: Int
        
        if let known = indexByStep[index] {
            position = known
        } else {
            let use = AntigravityTranslator.toolUse(id: String(index), name: name, input: input)
            
            position = result.toolEvents.count
            indexByStep[index] = position
            result.toolEvents.append(
                ToolEvent(
                    id: use.id,
                    name: name,
                    input: try? input.text(),
                    startedAt: date,
                    command: use.command
                )
            )
            // What was said ahead of a call is not the answer.
            result.finalText = ""
            events.append(.toolStarted(use))
        }
        
        guard isOver, result.toolEvents[position].completedAt == nil else { return events }
        
        let error = information?["error"]?["message"]?.stringValue
        let outcome = AntigravityTranslator.outcome(
            of: name,
            output: information?["output"]?.stringValue ?? "",
            error: error ?? (step["state"]?.stringValue == "ERROR" ? "agy says nothing of why" : nil)
        )
        
        result.toolEvents[position].completedAt = date
        result.toolEvents[position].isError = outcome.status == .failed
        result.toolEvents[position].result = outcome.output
        
        let event = result.toolEvents[position]
        
        return events + [.toolEnded(ToolUse(event), ToolOutcome(event))]
    }
}
