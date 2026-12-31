//
//  AntigravityHookInquiry.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Asks agy, before a turn and under its settings, whether it would run
/// Forge's hooks. Where its settings turn them off agy says nothing and runs
/// the tools, so a turn that needs them is not started on an agy that would.
/// It answers without a model and keeps no conversation of it.
struct AntigravityHookInquiry {
    // MARK: - Property
    let executable: String
    let configuration: AntigravityAgentConfiguration
    /// The folder with the hooks.
    let folder: String
    
    // MARK: - Initializer
    // MARK: - Public
    /// Returns where agy holds the hook running `command` at every event of Forge's.
    func confirm(running command: String) async throws {
        let result = try await Subprocess.run(
            executable: executable,
            arguments: ["--print", "/hooks", "--output-format", "json", "--no-server", "--add-dir", folder]
                + configuration.permissionArguments,
            cwd: configuration.workingDirectory,
            environment: configuration.environment,
            stdin: ""
        )
        
        try Task.checkCancellation()
        
        let answer = try? JSONDecoder().decode(JSONValue.self, from: Data(result.stdout.utf8))
        
        guard result.exitCode == 0, answer?["status"]?.stringValue == "SUCCESS" else {
            let detail = answer?["error"]?.stringValue
                ?? [result.stderr, result.stdout]
                    .map { text in text.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { text in !text.isEmpty }
                ?? "exit \(result.exitCode)"
            
            throw refusal("it did not say which hooks it runs: \(detail.prefix(300))")
        }
        
        // A line is a hook: its name, whether it is enabled, its event, its
        // matcher, its type and its command, a tab between two.
        let hooks = Lines.nonEmpty(answer?["response"]?.stringValue ?? "")
            .map { line in line.split(separator: "\t", omittingEmptySubsequences: false) }
            .filter { fields in fields.count >= 6 && fields[5...].joined(separator: "\t").contains(command) }
        
        for event in AntigravityToolHook.events {
            guard let hook = hooks.first(where: { fields in fields[2] == event }) else {
                throw refusal("it does not hold the one of \(event)")
            }
            
            guard hook[1] == "enabled" else { throw refusal("it holds the one of \(event) as \(hook[1])") }
        }
    }
    
    // MARK: - Private
    private func refusal(_ reason: String) -> BackendHookUnsupported {
        BackendHookUnsupported("agy would not run the hooks a tool handler needs: \(reason)")
    }
}
