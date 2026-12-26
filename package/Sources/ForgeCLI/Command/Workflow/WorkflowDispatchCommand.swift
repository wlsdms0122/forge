//
//  WorkflowDispatchCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/9/26.
//

import ArgumentParser
import Forge
import Foundation

struct WorkflowDispatchCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "dispatch",
        abstract: "Dispatch a workflow run.",
        discussion: """
            Runs the workflow at a path, or an inline workflow by
            `--spec` (JSON, one procedure; the run is named `<inline>` and
            gated by that sigil).

            IDENTITY & ENVELOPE
                The bearer token (FORGE_ACCESS_TOKEN or --token) carries the
                caller's identity. A workflow subprocess's injected token is
                a cli:<workflow> token: root / correlator / parameters /
                origin are then inherited from the parent run server-side
                and the corresponding flags are ignored (a nested run cannot
                forge its own coordinates). An operator token (system:*)
                carries no parent, so --parameters / --correlator / --origin
                / --root-id / --parent-id apply.

            BLOCKING vs --async vs --stream
                `dispatch` blocks until the workflow completes and returns
                the full result. Pass --async to return as soon as the run
                is dispatched: { run_id, path, status: "running" }.
                Fire-and-forget: the run continues in the background and is
                observable in the forge log.

                Pass --stream to keep the connection open and print the
                run's progress as JSONL, one object per line:
                  { "kind": "workflow.event", "event": "step.started", ... }
                  ...
                  { "kind": "workflow.result", "result": {...final result...} }
                What an agent step's agent says and the tool calls it makes
                come as they happen: `agent.message`, `agent.tool_started`
                and `agent.tool_ended` events under the step that sent the
                turn, and `agent.context_added` for a text a `tool_end`
                handler hands it. Child workflows dispatched by the run share its
                root and stream too. Disconnecting does NOT cancel the run
                (use `workflow cancel`). --stream implies JSON output and is
                mutually exclusive with --async.

            Example values (`<path>`, JSON contents, etc.) are placeholders;
            substitute paths of your own.

            EXAMPLE
                forge workflow dispatch <path> \\
                    --inputs '{"user_input":"..."}'

                forge workflow dispatch <path> --async \\
                    --inputs '{"channel":"<channel-id>"}'
            """
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Argument(help: "The workflow's path, absolute or under the working directory, e.g. `bot/code-review.yaml`. Omit when using --spec.")
    var path: String?
    
    @Option(help: "Inline workflow JSON, one procedure; use instead of the path argument.")
    var spec: String?
    
    @Option(help: "Workflow inputs as a JSON object (default: {}).")
    var inputs: String?
    
    @Option(help: "Caller passthrough as a JSON object, carried in the log envelope only.")
    var parameters: String?
    
    @Option(help: "Opaque correlator string, ridden through to `service.message` frames.")
    var correlator: String?
    
    @Option(help: "Trigger as JSON, e.g. {\"kind\":\"manual\",\"id\":\"...\"}.")
    var origin: String?
    
    @Option(name: .customLong("root-id"), help: "Parent root id (node tree root) to inherit.")
    var rootID: String?
    
    @Option(name: .customLong("parent-id"), help: "Parent node id to attach under.")
    var parentNodeID: String?
    
    @Flag(
        name: .customLong("async"),
        help: "Return as soon as the run is dispatched, without blocking for the result."
    )
    var isAsync: Bool = false
    
    @Flag(help: "Stream the run's progress as JSONL (workflow.event lines, then a workflow.result line).")
    var stream: Bool = false
    
    @Flag(help: "Emit the result as JSON (default: readable result).")
    var json: Bool = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "workflow dispatch")
        
        var requestParameters: [String: JSONValue] = ["async": .bool(isAsync)]
        
        if let path { requestParameters["path"] = .string(path) }
        if let spec { requestParameters["spec"] = JSONValue(objectArgument: spec, flag: "--spec") }
        
        requestParameters["inputs"] = inputs
            .map { value in JSONValue(objectArgument: value, flag: "--inputs") } ?? [:]
        
        if let parameters {
            requestParameters["parameters"] = JSONValue(objectArgument: parameters, flag: "--parameters")
        }
        
        if let correlator { requestParameters["correlator"] = .string(correlator) }
        
        if let origin {
            requestParameters["origin"] = JSONValue(objectArgument: origin, flag: "--origin")
        }
        
        if rootID != nil || parentNodeID != nil {
            var root: [String: JSONValue] = [:]
            
            if let rootID { root["root_id"] = .string(rootID) }
            if let parentNodeID { root["parent_id"] = .string(parentNodeID) }
            
            requestParameters["root"] = .object(root)
        }
        
        if stream {
            guard !isAsync else {
                die("workflow dispatch: --stream and --async are mutually exclusive", code: 4)
            }
            
            runStream(client, requestParameters: requestParameters)
        }
        
        client.call("workflow.dispatch", requestParameters).printResult(json: json)
        
        Self.exit()
    }
    
    // MARK: - Private
    private func runStream(_ client: Client, requestParameters: [String: JSONValue]) -> Never {
        var streamParameters = requestParameters
        streamParameters["token"] = .string(client.token)
        streamParameters.removeValue(forKey: "async")
        
        guard let requestData = RPC.requestLine(
            method: "workflow.dispatch_stream",
            params: streamParameters
        )
        else {
            die("workflow dispatch: encode request failed", code: 4)
        }
        
        guard let socket = StreamSocket(path: client.socketPath) else {
            die("workflow dispatch: connect failed (socket=\(client.socketPath))", code: 5)
        }
        
        defer { socket.close() }
        
        guard socket.writeLine(requestData) else {
            die("workflow dispatch: write failed", code: 5)
        }
        
        guard let ackFrame = socket.readFrame() else {
            die("workflow dispatch: no ack from daemon", code: 5)
        }
        
        if case let .err(type, message) = RPC.parseFrame(ackFrame) {
            client.fail(type: type, message: message)
        }
        
        FileHandle.standardOutput.write(line: String(decoding: ackFrame, as: UTF8.self))
        
        while let frame = socket.readFrame() {
            FileHandle.standardOutput.write(line: String(decoding: frame, as: UTF8.self))
            
            if let object = try? JSONDecoder().decode(JSONValue.self, from: frame),
                object["kind"]?.stringValue == "workflow.result" {
                Self.exit()
            }
        }
        
        die("workflow dispatch: stream ended without a workflow.result", code: 5)
    }
}
