//
//  ForgeVocabulary.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation
import Warp
import WarpStandard
import WarpSyntax
import WarpYAML

/// What Forge lends a workflow: the library document the binary carries,
/// written in the YAML notation over the native verbs, the natives, and the
/// standard vocabulary, with the front end a workflow written over them is
/// read with.
struct ForgeVocabulary: Sendable {
    // MARK: - Property
    // The structs forge's verbs return.
    static let runType: Warp.Name = "Forge.Run"
    static let originType: Warp.Name = "Forge.Origin"
    // Which session an `invoke` speaks through, where it is not one of its own.
    static let sessionType: Warp.Name = "Forge.Session"
    // When the daemon compacts a kept session, which `invoke` takes.
    static let compactionType: Warp.Name = "Forge.Compaction"
    // Whose compaction shrinks a session's conversation, which `invoke` takes.
    static let compactionModeType: Warp.Name = "Forge.CompactionMode"
    
    // The handlers an `invoke` takes under `on`, and the turn one of them is handed.
    static let eventsType: Warp.Name = "Forge.Events"
    static let turnType: Warp.Name = "Forge.Turn"
    // A tool call a tool handler is handed, what `tool_start` returns of it
    // and how it ended.
    static let toolUseType: Warp.Name = "Forge.ToolUse"
    static let toolCallType: Warp.Name = "Forge.ToolCall"
    static let toolDecisionType: Warp.Name = "Forge.ToolDecision"
    static let toolOutcomeType: Warp.Name = "Forge.ToolOutcome"
    static let toolStatusType: Warp.Name = "Forge.ToolStatus"
    
    // The fields of `Forge.Events`: an event's name, and the type of its
    // handler, which an `invoke` may leave out.
    static let eventsFields: [Warp.Name: TypeExpression] = [
        "session_start": handler(),
        "context_start": handler(),
        "turn_start": handler(handed: .string),
        "turn_end": handler(handed: .named(turnType)),
        "tool_start": toolHandler(handed: .named(toolUseType), returns: .optional(.named(toolDecisionType))),
        "tool_end": toolHandler(handed: .named(toolUseType), .named(toolOutcomeType), returns: .optional(.string))
    ]
    
    // The modules the front end is handed: the library a workflow writes
    // under `uses:`, and the native verbs the library is written over.
    static let module: WarpYAML.Name = "Forge"
    static let nativeModule: WarpYAML.Name = "Native"
    
    // The library's document, the one a workflow uses.
    let library: Value
    
    // What every link holds beside the workflows: the library, the native
    // verbs under it and the standard vocabulary.
    let linkables: [Module]
    
    // The verbs a workflow writes, the library's procedures.
    let verbs: Set<Warp.Name>
    
    // The one front end forge reads a workflow with, depending on the library.
    let frontend: YAMLFrontend
    
    // MARK: - Initializer
    init() throws {
        // The types are the library's, so a workflow names them, and the
        // natives' too, whose signatures are written in them.
        let types = Data(Library.typeInterface.utf8)
        let natives = [
            Dependency.interface(types, module: Self.nativeModule),
            Dependency.interface(Data(Library.nativeInterface.utf8), module: Self.nativeModule)
        ]
        let spent = try YAMLFrontend().depending(on: natives).document(from: Library.text)
        let library = try BinaryEncoding().value(from: spent.document)
        let loaded = try Loader().load(library)
        
        self.library = library
        self.linkables = [loaded, try Self.natives()] + Module.standard
        self.verbs = Set(loaded.procedures.keys)
        self.frontend = try YAMLFrontend().depending(
            on: natives + [.interface(types, module: Self.module), .text(Library.text, module: Self.module)]
        )
    }
    
    // MARK: - Public
    /// The native verbs the library is written over, each with the signature
    /// its action declares.
    static func natives() throws -> Module {
        try Module(
            types: [
                runType: .struct(["run_id": .string, "root_id": .string]),
                originType: .struct(["kind": .string, "id": .optional(.string)]),
                sessionType: .enum(["shared": [:], "named": ["name": .string]]),
                compactionType: .enum(["auto": [:], "none": [:], "limit": ["tokens": .int]]),
                compactionModeType: .enum(["auto": [:], "builtin": [:], "provider": [:]]),
                eventsType: .struct(eventsFields),
                turnType: .struct(
                    [
                        "prompt": .string,
                        "failed": .bool,
                        "text": .string,
                        "tools": .array(.named(toolCallType)),
                        "unread": .array(.string)
                    ]
                ),
                toolCallType: .struct(
                    [
                        "use": .named(toolUseType),
                        "outcome": .named(toolOutcomeType),
                        "added_context": .optional(.string)
                    ]
                ),
                toolUseType: .struct(
                    [
                        "id": .string,
                        "name": .string,
                        "input": .any,
                        "command": .optional(.string),
                        "subagent": .bool
                    ]
                ),
                toolDecisionType: .enum(["allow": [:], "deny": ["reason": .string]]),
                toolOutcomeType: .struct(["status": .named(toolStatusType), "output": .string]),
                toolStatusType: .enum(["succeeded": [:], "failed": [:], "denied": [:]])
            ],
            procedures: [
                "Forge.Native.shell": Procedure(signature: ShellAction.signature, implementation: ShellAction()),
                "Forge.Native.extract": Procedure(signature: ExtractQuery.signature, implementation: ExtractQuery()),
                "Forge.Native.events": Procedure(signature: EventsQuery.signature, implementation: EventsQuery()),
                "Forge.Native.agent": Procedure(signature: AgentAction.signature, implementation: AgentAction()),
                "Forge.Native.compact": Procedure(
                    signature: CompactAction.signature,
                    implementation: CompactAction()
                ),
                "Forge.Native.invoke": Procedure(signature: InvokeAction.signature, implementation: InvokeAction()),
                "Forge.Native.dispatch": Procedure(
                    signature: DispatchAction.signature,
                    implementation: DispatchAction()
                ),
                "Forge.Native.send": Procedure(signature: SendAction.signature, implementation: SendAction()),
                "Forge.Native.resource": Procedure(
                    signature: ResourceAction.signature,
                    implementation: ResourceAction()
                ),
                "Forge.Native.locate": Procedure(signature: LocateAction.signature, implementation: LocateAction()),
                "Forge.Native.run": Procedure(signature: RunAction.signature, implementation: RunAction()),
                "Forge.Native.origin": Procedure(signature: OriginAction.signature, implementation: OriginAction())
            ]
        )
    }
    
    // MARK: - Private
    private static func handler(handed parameters: TypeExpression...) -> TypeExpression {
        .optional(.procedure(ProcedureType(parameters: parameters, returns: .null, failing: .anything)))
    }
    
    /// The tool calls of a turn come beside one another, so their handlers are isolated.
    private static func toolHandler(handed parameters: TypeExpression..., returns: TypeExpression) -> TypeExpression {
        .optional(
            .procedure(
                ProcedureType(parameters: parameters, returns: returns, failing: .anything),
                .unstated,
                .isolated
            )
        )
    }
}
