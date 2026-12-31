//
//  Library.swift
//  Forge
//
//  Written by tool/embed-library.sh. Edit the files in lib and run it again.
//

import Foundation

/// The texts of `lib/Forge.yaml`, `lib/warp/Forge.interface.warpt` and
/// `lib/warp/Native.interface.warpt`, as they stand in the repository.
enum Library {
    static let text = """
        # Forge's grammar: the verbs a workflow writes, each over the native verb
        # the daemon lends a run, with its parameters named, its defaults and the
        # closure type its body takes.
        name: Forge
        uses: [Native]
        
        procedures:
          shell:
            description: Runs a command, holding one of the daemon's step slots while it runs, and returns what it wrote to standard output.
            access: public
            isolated: true
            parameters:
              - command: { type: Array<String>, hint: "the executable and its arguments" }
              - cwd: { type: String?, hint: "the directory it runs in: an absolute path, `<package>:<path>`, or one under the working directory, which for a workflow of a package is the package; the daemon's own where left out" }
              - env: { type: "Dictionary<String, String>", default: {}, hint: "variables set over the daemon's environment" }
              - stdin: { type: String?, hint: "what the command reads on its standard input" }
              - timeout: { type: Double?, hint: "seconds before the command fails with timeout" }
            returns: String
            failing: [nonzero_exit, timeout]
            result:
              call:
                procedure: Forge.Native.shell
                arguments: [ { ref: command }, { ref: cwd }, { ref: env }, { ref: stdin }, { ref: timeout } ]
        
          extract:
            description: Reads the values outputs names out of a text, usually what shell returned, and returns them by name with the whole text under _raw.
            access: public
            const: true
            isolated: true
            parameters:
              - text: String
              - outputs: { type: "Dictionary<String, Any>", hint: "a name and its extractor each: a JSONPath, or a dictionary of path, regex or line with type and default" }
            returns: "Dictionary<String, Any>"
            failing: [extract_refused]
            result:
              call:
                procedure: Forge.Native.extract
                arguments: [ { ref: text }, { ref: outputs } ]
        
          invoke:
            description: Opens an agent session with these settings and calls body inside it. What body returns is what invoke returns.
            access: public
            isolated: true
            parameters:
              - model: { type: String?, hint: "<provider>[:<model>], the backend's own where left out" }
              - effort: { type: String?, hint: "how deeply the model thinks, handed to the backend as it is written; the backend's own where left out" }
              - permission: { type: String?, hint: "what the agent is let do, a name the daemon's config says the meaning of on each backend: read, write, full or one of its own; the backend's own settings where left out" }
              - env_extra: { type: "Dictionary<String, String>", default: {}, hint: "variables set over the agent's environment" }
              - cwd: { type: String?, hint: "the directory the session works in: an absolute path, `<package>:<path>`, or one under the working directory, which for a workflow of a package is the package; the backend's own where left out" }
              - session: { type: Forge.Session?, hint: "the session the body speaks through: shared the session of an enclosing invoke where there is one, named the session of that name kept past this invoke, made where there is none; left out, one of the invoke's own, which ends with it" }
              - on: { type: Forge.Events?, hint: "the handlers of the events of the session, its turns and their tool calls, made by events; none where left out" }
              - compact: { type: Forge.Compaction, default: { case: auto }, hint: "when the daemon compacts a kept session as an invoke takes it up: auto past the daemon's sizes, none never, limit past its tokens; the session's own where it already exists" }
              - compact_mode: { type: Forge.CompactionMode, default: { case: auto }, hint: "whose compaction shrinks the conversation: auto the provider's own where it has one and Forge's where it has none, provider the provider's own, builtin Forge's, which has the conversation summarize itself and opens a new one with the summary; the session's own where it already exists" }
              - timeout: { type: Double?, hint: "seconds before the invoke fails with timeout, the wait for a held session counted" }
              - body: { type: "() throws -> some Result", hint: "the turns the session runs" }
            returns: some Result
            failing: anything
            result:
              call:
                procedure: Forge.Native.invoke
                arguments: [ { ref: model }, { ref: effort }, { ref: permission }, { ref: env_extra }, { ref: cwd }, { ref: session }, { ref: on }, { ref: compact }, { ref: compact_mode }, { ref: timeout }, { ref: body } ]
        
          events:
            description: The handlers an invoke brings for the events of its session, of the turns it sends and of the tool calls of the session's turns, each under its event's name and none for an event left out.
            access: public
            const: true
            parameters:
              - session_start: { type: "(() throws -> Null)?", hint: "run inside the session before a turn once the backend has opened it: the session is new, or the conversation a kept one named was gone" }
              - context_start: { type: "(() throws -> Null)?", hint: "what builds the session's context; run inside the session before a turn whenever the conversation holds none of it: the session started, or was compacted since this last ran" }
              - turn_start: { type: "((String) throws -> Null)?", hint: "run before each turn the body sends, handed its prompt" }
              - turn_end: { type: "((Forge.Turn) throws -> Null)?", hint: "run after each turn the body sends, returned or failed, handed the turn" }
              - tool_start: { type: "(isolated (Forge.ToolUse) throws -> Forge.ToolDecision?)?", hint: "run before each tool call of the session's turns, handed the call; returns allow, deny with a reason, or null for no decision" }
              - tool_end: { type: "(isolated (Forge.ToolUse, Forge.ToolOutcome) throws -> String?)?", hint: "run after each tool call of the session's turns, handed the call and how it ended: succeeded, failed or denied; returns a text the agent that made the call reads next, or null for none" }
            returns: Forge.Events
            result:
              call:
                procedure: Forge.Native.events
                arguments: [ { ref: session_start }, { ref: context_start }, { ref: turn_start }, { ref: turn_end }, { ref: tool_start }, { ref: tool_end } ]
        
          agent:
            description: One prompt turn in the session the enclosing invoke opened, holding a step slot, and the reply.
            access: public
            isolated: true
            parameters:
              - prompt: { type: String, hint: "what the turn asks" }
              - attachments: { type: Array<String>, default: [], hint: "the files the prompt goes with, images and PDFs as the backend takes them: each an absolute path, `<package>:<path>`, or one under the working directory, which for a workflow of a package is the package" }
            returns: String
            failing: [nonzero_exit, unavailable]
            result:
              call:
                procedure: Forge.Native.agent
                arguments: [ { ref: prompt }, { ref: attachments } ]
        
          compact:
            description: Compacts the conversation of the session the enclosing invoke opened, holding a step slot, whatever the session's own compact says. False where the session has had no turn to compact.
            access: public
            isolated: true
            returns: Bool
            failing: [nonzero_exit, unavailable]
            result:
              call:
                procedure: Forge.Native.compact
        
          dispatch:
            description: Runs the workflow at a path as a run of its own, with its own policy check, slot and ledger, and returns the value the workflow returns.
            access: public
            isolated: true
            parameters:
              - path: { type: String, hint: "the workflow to run: an absolute path, `<package>:<path>`, or one under the working directory, which for a workflow of a package is the package" }
              - inputs: { type: "Dictionary<String, Any>", default: {}, hint: "its inputs by name" }
              - timeout: { type: Double?, hint: "seconds before the child fails with timeout" }
            returns: Any
            failing: [child_run_failed, timeout]
            result:
              call:
                procedure: Forge.Native.dispatch
                arguments: [ { ref: path }, { ref: inputs }, { ref: timeout } ]
        
          send:
            description: Hands a payload to the registered service of a name, holding no step slot while it waits, and returns what the service answers.
            access: public
            isolated: true
            parameters:
              - service: { type: String, hint: "the name the service is registered under" }
              - payload: { type: "Dictionary<String, Any>", default: {}, hint: "what the service reads, which is the service's to say" }
              - timeout: { type: Double?, hint: "seconds before the wait for the answer fails with timeout" }
            returns: Any
            failing: [service_failed, service_unavailable, timeout]
            result:
              call:
                procedure: Forge.Native.send
                arguments: [ { ref: service }, { ref: payload }, { ref: timeout } ]
        
          resource:
            description: Reads a resource file and renders it as a template over inputs.
            access: public
            isolated: true
            parameters:
              - path: { type: String, hint: "the file: an absolute path, `<package>:<path>`, or one under the working directory, which for a workflow of a package is the package" }
              - inputs: { type: "Dictionary<String, Any>", default: {}, hint: "what ${name} in the file stands for" }
            returns: String
            result:
              call:
                procedure: Forge.Native.resource
                arguments: [ { ref: path }, { ref: inputs } ]
        
          locate:
            description: The absolute path of a resource file, which is not read.
            access: public
            isolated: true
            parameters:
              - path: { type: String, hint: "the file: an absolute path, `<package>:<path>`, or one under the working directory, which for a workflow of a package is the package" }
            returns: String
            result:
              call:
                procedure: Forge.Native.locate
                arguments: [ { ref: path } ]
        
          run:
            description: This run's id, and the id of the run that started the chain.
            access: public
            isolated: true
            returns: Forge.Run
            result: { call: { procedure: Forge.Native.run } }
        
          origin:
            description: What started this run, and the id of the schedule or caller where there is one.
            access: public
            isolated: true
            returns: Forge.Origin
            result: { call: { procedure: Forge.Native.origin } }
        """
    
    static let typeInterface = """
        (interface "0.1")
        
        (enum Forge.Compaction
          (case auto)
          (case limit (field tokens Int))
          (case none))
        
        (enum Forge.CompactionMode
          (case auto)
          (case builtin)
          (case provider))
        
        (struct Forge.Events
          (field context_start (optional (procedure (parameters) (failing (anything)) (returns Null))))
          (field session_start (optional (procedure (parameters) (failing (anything)) (returns Null))))
          (field tool_end (optional (procedure (isolated) (parameters Forge.ToolUse Forge.ToolOutcome) (failing (anything)) (returns (optional String)))))
          (field tool_start (optional (procedure (isolated) (parameters Forge.ToolUse) (failing (anything)) (returns (optional Forge.ToolDecision)))))
          (field turn_end (optional (procedure (parameters Forge.Turn) (failing (anything)) (returns Null))))
          (field turn_start (optional (procedure (parameters String) (failing (anything)) (returns Null)))))
        
        (struct Forge.Origin
          (field id (optional String))
          (field kind String))
        
        (struct Forge.Run
          (field root_id String)
          (field run_id String))
        
        (enum Forge.Session
          (case named (field name String))
          (case shared))
        
        (struct Forge.ToolCall
          (field added_context (optional String))
          (field outcome Forge.ToolOutcome)
          (field use Forge.ToolUse))
        
        (enum Forge.ToolDecision
          (case allow)
          (case deny (field reason String)))
        
        (struct Forge.ToolOutcome
          (field output String)
          (field status Forge.ToolStatus))
        
        (enum Forge.ToolStatus
          (case denied)
          (case failed)
          (case succeeded))
        
        (struct Forge.ToolUse
          (field command (optional String))
          (field id String)
          (field input Any)
          (field name String)
          (field subagent Bool))
        
        (struct Forge.Turn
          (field failed Bool)
          (field prompt String)
          (field text String)
          (field tools (array Forge.ToolCall))
          (field unread (array String)))
        """
    
    static let nativeInterface = """
        (interface "0.1")
        
        (procedure Forge.Native.agent
          (isolated)
          (parameter prompt (type String))
          (parameter attachments (type (array String)))
          (returns String)
          (failing nonzero_exit unavailable))
        
        (procedure Forge.Native.compact
          (isolated)
          (returns Bool)
          (failing nonzero_exit unavailable))
        
        (procedure Forge.Native.dispatch
          (isolated)
          (parameter path (type String))
          (parameter inputs (type (dictionary String Any)))
          (parameter timeout (type (optional Double)))
          (returns Any)
          (failing child_run_failed timeout))
        
        (procedure Forge.Native.events
          (const)
          (parameter session_start (type (optional (procedure (parameters) (failing (anything)) (returns Null)))))
          (parameter context_start (type (optional (procedure (parameters) (failing (anything)) (returns Null)))))
          (parameter turn_start (type (optional (procedure (parameters String) (failing (anything)) (returns Null)))))
          (parameter turn_end (type (optional (procedure (parameters Forge.Turn) (failing (anything)) (returns Null)))))
          (parameter tool_start (type (optional (procedure (isolated) (parameters Forge.ToolUse) (failing (anything)) (returns (optional Forge.ToolDecision))))))
          (parameter tool_end (type (optional (procedure (isolated) (parameters Forge.ToolUse Forge.ToolOutcome) (failing (anything)) (returns (optional String))))))
          (returns Forge.Events))
        
        (procedure Forge.Native.extract
          (const)
          (isolated)
          (parameter text (type String))
          (parameter outputs (type (dictionary String Any)))
          (returns (dictionary String Any))
          (failing extract_refused))
        
        (procedure Forge.Native.invoke
          (isolated)
          (parameter model (type (optional String)))
          (parameter effort (type (optional String)))
          (parameter permission (type (optional String)))
          (parameter env_extra (type (dictionary String String)))
          (parameter cwd (type (optional String)))
          (parameter session (type (optional Forge.Session)))
          (parameter on (type (optional Forge.Events)))
          (parameter compact (type Forge.Compaction))
          (parameter compact_mode (type Forge.CompactionMode))
          (parameter timeout (type (optional Double)))
          (parameter body (type (procedure (parameters) (failing (anything)) (returns (some Result)))))
          (returns (some Result))
          (failing (anything)))
        
        (procedure Forge.Native.locate
          (isolated)
          (parameter path (type String))
          (returns String))
        
        (procedure Forge.Native.origin
          (isolated)
          (returns Forge.Origin))
        
        (procedure Forge.Native.resource
          (isolated)
          (parameter path (type String))
          (parameter inputs (type (dictionary String Any)))
          (returns String))
        
        (procedure Forge.Native.run
          (isolated)
          (returns Forge.Run))
        
        (procedure Forge.Native.send
          (isolated)
          (parameter service (type String))
          (parameter payload (type (dictionary String Any)))
          (parameter timeout (type (optional Double)))
          (returns Any)
          (failing service_failed service_unavailable timeout))
        
        (procedure Forge.Native.shell
          (isolated)
          (parameter command (type (array String)))
          (parameter cwd (type (optional String)))
          (parameter env (type (dictionary String String)))
          (parameter stdin (type (optional String)))
          (parameter timeout (type (optional Double)))
          (returns String)
          (failing nonzero_exit timeout))
        """
}
