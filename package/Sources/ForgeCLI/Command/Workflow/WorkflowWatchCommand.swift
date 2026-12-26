//
//  WorkflowWatchCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 12/26/26.
//

import ArgumentParser
import Forge
import Foundation

struct WorkflowWatchCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "watch",
        abstract: "Follow the states of runs, whoever started them.",
        discussion: """
            Prints JSONL, one object per line: first the runs as they stand,
            then a run each time its state changes:
              { "id": "...", "result": { "runs": [ {...run...}, ... ] } }
              { "kind": "workflow.run", "run": {...run...} }
              ...
            A run's `state` is queued, running, cancelling or ended. An ended
            run has a `status`, ok or failed, and a failed one an `error`. The
            first line holds the active runs and the last 1,024 that ended.

            With a run id, only that run and the runs below it are told of,
            and the command exits 0 once that run has ended, however it
            ended. A run that is not in the first line is over, and the
            daemon no longer knows how it ended: the command exits 0 on it
            too. Without a run id it goes on until it is interrupted.

            The command exits 5 where the daemon closes the connection, as
            when it stops, or when the reader fell so far behind that the
            daemon forgot an end it had not read. Run it again: a run you
            knew that is not in the new first line is over.

            A workflow subprocess's token sees its own run and the runs below
            it. Interrupting the command stops no run.

            EXAMPLE
                forge workflow watch wf-1A2B3C4D
            """
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Argument(help: "Run id to follow, with the runs below it. Omit to follow every run.")
    var runID: String?
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "workflow watch")
        let (socket, acknowledgement) = client.open(
            "workflow.watch",
            runID.map { runID in ["run_id": .string(runID)] } ?? [:]
        )
        
        defer { socket.close() }
        
        FileHandle.standardOutput.write(line: String(decoding: acknowledgement, as: UTF8.self))
        
        let runs = try JSONDecoder().decode(JSONValue.self, from: acknowledgement)["result"]?["runs"]?.arrayValue ?? []
        
        if runID != nil, !runs.contains(where: isTargetActive) { return }
        
        while let frame = socket.readFrame() {
            FileHandle.standardOutput.write(line: String(decoding: frame, as: UTF8.self))
            
            if let run = try JSONDecoder().decode(JSONValue.self, from: frame)["run"], isTargetEnded(run) { return }
        }
        
        die("workflow watch: the daemon closed the connection", code: 5)
    }
    
    // MARK: - Private
    private func isTargetActive(_ run: JSONValue) -> Bool {
        run["run_id"]?.stringValue == runID && run["state"] != "ended"
    }
    
    private func isTargetEnded(_ run: JSONValue) -> Bool {
        run["run_id"]?.stringValue == runID && run["state"] == "ended"
    }
}
