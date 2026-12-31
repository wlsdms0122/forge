//
//  SessionJournalEntry.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// One line of a named session's journal: what Forge itself observed of a turn
/// across any backend, without reading backend-private files.
enum SessionJournalEntry: Sendable, Equatable, Codable {
    struct AttachmentReference: Sendable, Equatable, Codable {
        // MARK: - Property
        let path: String
        let kind: String
        
        // MARK: - Initializer
        init(path: String, kind: String) {
            self.path = path
            self.kind = kind
        }
        
        // MARK: - Public
        // MARK: - Private
    }
    
    private enum CodingKeys: String, CodingKey {
        case kind
        case text
        case prompt
        case attachments
        case id
        case name
        case command
        case input
        case subagent
        case status
        case output
        case error
    }
    
    private enum Kind: String, Codable {
        case summary
        case turnStart = "turn_start"
        case message
        case toolStart = "tool_start"
        case toolEnd = "tool_end"
        case contextAdded = "context_added"
        case turnEnd = "turn_end"
        case turnFailed = "turn_failed"
        case compacted
    }
    
    // MARK: - Property
    case summary(String)
    case turnStart(prompt: String, attachments: [AttachmentReference])
    case message(String)
    case toolStart(id: String, name: String, command: String?, input: String?, subagent: Bool)
    case toolEnd(id: String, name: String, status: String, output: String)
    case contextAdded(id: String, name: String, text: String)
    case turnEnd(text: String)
    case turnFailed(error: String)
    case compacted
    
    // MARK: - Initializer
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        
        switch kind {
        case .summary:
            self = .summary(try container.decode(String.self, forKey: .text))
        
        case .turnStart:
            self = .turnStart(
                prompt: try container.decode(String.self, forKey: .prompt),
                attachments: try container.decodeIfPresent([AttachmentReference].self, forKey: .attachments) ?? []
            )
        
        case .message:
            self = .message(try container.decode(String.self, forKey: .text))
        
        case .toolStart:
            self = .toolStart(
                id: try container.decode(String.self, forKey: .id),
                name: try container.decode(String.self, forKey: .name),
                command: try container.decodeIfPresent(String.self, forKey: .command),
                input: try container.decodeIfPresent(String.self, forKey: .input),
                subagent: try container.decodeIfPresent(Bool.self, forKey: .subagent) ?? false
            )
        
        case .toolEnd:
            self = .toolEnd(
                id: try container.decode(String.self, forKey: .id),
                name: try container.decode(String.self, forKey: .name),
                status: try container.decode(String.self, forKey: .status),
                output: try container.decode(String.self, forKey: .output)
            )
        
        case .contextAdded:
            self = .contextAdded(
                id: try container.decode(String.self, forKey: .id),
                name: try container.decode(String.self, forKey: .name),
                text: try container.decode(String.self, forKey: .text)
            )
        
        case .turnEnd:
            self = .turnEnd(text: try container.decode(String.self, forKey: .text))
        
        case .turnFailed:
            self = .turnFailed(error: try container.decode(String.self, forKey: .error))
        
        case .compacted:
            self = .compacted
        }
    }
    
    // MARK: - Public
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        switch self {
        case let .summary(text):
            try container.encode(Kind.summary, forKey: .kind)
            try container.encode(text, forKey: .text)
        
        case let .turnStart(prompt, attachments):
            try container.encode(Kind.turnStart, forKey: .kind)
            try container.encode(prompt, forKey: .prompt)
            if !attachments.isEmpty { try container.encode(attachments, forKey: .attachments) }
        
        case let .message(text):
            try container.encode(Kind.message, forKey: .kind)
            try container.encode(text, forKey: .text)
        
        case let .toolStart(id, name, command, input, subagent):
            try container.encode(Kind.toolStart, forKey: .kind)
            try container.encode(id, forKey: .id)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(command, forKey: .command)
            try container.encodeIfPresent(input, forKey: .input)
            if subagent { try container.encode(true, forKey: .subagent) }
        
        case let .toolEnd(id, name, status, output):
            try container.encode(Kind.toolEnd, forKey: .kind)
            try container.encode(id, forKey: .id)
            try container.encode(name, forKey: .name)
            try container.encode(status, forKey: .status)
            try container.encode(output, forKey: .output)
        
        case let .contextAdded(id, name, text):
            try container.encode(Kind.contextAdded, forKey: .kind)
            try container.encode(id, forKey: .id)
            try container.encode(name, forKey: .name)
            try container.encode(text, forKey: .text)
        
        case let .turnEnd(text):
            try container.encode(Kind.turnEnd, forKey: .kind)
            try container.encode(text, forKey: .text)
        
        case let .turnFailed(error):
            try container.encode(Kind.turnFailed, forKey: .kind)
            try container.encode(error, forKey: .error)
        
        case .compacted:
            try container.encode(Kind.compacted, forKey: .kind)
        }
    }
    
    // MARK: - Private
}
