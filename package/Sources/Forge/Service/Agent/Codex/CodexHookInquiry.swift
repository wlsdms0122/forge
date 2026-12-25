//
//  CodexHookInquiry.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// Asks codex, before a turn and under its settings, whether it would run
/// Forge's hooks. Codex passes over a hook it does not trust and says nothing,
/// so a turn that needs them is not started on a codex that would.
struct CodexHookInquiry {
    // MARK: - Property
    private static let events = ["PreToolUse", "PostToolUse"]
    // The wait for a step slot counts against a hook, so the limit is a day.
    private static let timeoutSeconds = 86_400
    // The first codex that keeps a tool from running where its hook fails.
    private static let oldestVersion = [0, 173, 0]
    // The options that move codex to a folder `app-server` does not look in.
    private static let folderOptions: Set<String> = ["--cd", "-C"]
    private static let answerID = 2
    
    let executable: String
    let configuration: CodexAgentConfiguration
    /// The arguments of the turn that say its settings.
    let agentArguments: [String]
    
    // MARK: - Initializer
    // MARK: - Public
    /// The arguments that have codex run the command at every tool's start and
    /// end, which codex said it would under the turn's settings.
    func arguments(running command: String) async throws -> [String] {
        if let option = configuration.permissionArguments.first(where: Self.folderOptions.contains) {
            throw refusal("the permission holds \(option), and codex does not say what hooks run in another folder")
        }
        
        let hooks = Self.events.flatMap { event in ["-c", Self.declaration(of: command, at: event)] }
        let offered = try await listed(command, under: hooks)
        let trusting = hooks + ["-c", Self.trust(in: offered)]
        
        if let hook = try await listed(command, under: trusting).first(where: { hook in !hook.isRun }) {
            throw refusal("it holds the one of \(hook.eventName) as \(hook.enabled ? hook.trustStatus : "disabled")")
        }
        
        return trusting
    }
    
    // MARK: - Private
    private static func declaration(of command: String, at event: String) -> String {
        // Forge holds what its hooks add to a length of its own, and past
        // codex's an agent reads a part of the text.
        let handler = "{type=\"command\",command=\(CodexTranslator.tomlString(command)),timeout=\(timeoutSeconds)"
            + ",onFailure=\"block\",additionalContextLimit=0}"
        
        return "hooks.\(event)=[{matcher=\"*\",hooks=[\(handler)]}]"
    }
    
    private static func trust(in hooks: [CodexHook]) -> String {
        let states = hooks.map { hook in
            "\(CodexTranslator.tomlString(hook.key))={trusted_hash=\(CodexTranslator.tomlString(hook.currentHash))}"
        }
        
        return "hooks.state={\(states.joined(separator: ","))}"
    }
    
    /// The numbers of `forge/0.179.0 (Mac OS ...)`, the user agent codex gives the one that asks.
    private static func version(in userAgent: String) -> [Int]? {
        guard let match = userAgent.firstMatch(of: /\/(\d+)\.(\d+)\.(\d+)/) else { return nil }
        
        return [match.1, match.2, match.3].compactMap { number in Int(number) }
    }
    
    private static func message(_ line: Data) -> JSONValue? {
        try? JSONDecoder().decode(JSONValue.self, from: line)
    }
    
    /// The hooks of this command codex has under the turn's settings and
    /// these arguments, one at each event.
    private func listed(_ command: String, under arguments: [String]) async throws -> [CodexHook] {
        let (userAgent, answer, detail) = try await ask(under: arguments)
        
        if let version = userAgent.flatMap(Self.version), version.lexicographicallyPrecedes(Self.oldestVersion) {
            let spelled = version.map(String.init).joined(separator: ".")
            
            throw refusal("codex \(spelled) runs a tool whose hook failed, and 0.173.0 is the first that does not")
        }
        
        guard userAgent.flatMap(Self.version) != nil, let entry = answer?["result"]?["data"]?.arrayValue?.first else {
            throw refusal("it did not say which hooks it runs: \(answer?["error"]?["message"]?.stringValue ?? detail)")
        }
        
        let hooks = (entry["hooks"]?.arrayValue ?? [])
            .compactMap { hook in try? hook.decoded(as: CodexHook.self) }
            .filter { hook in hook.command == command }
        
        guard hooks.count == Self.events.count else {
            let errors = (entry["errors"]?.arrayValue ?? []).compactMap { error in error["message"]?.stringValue }
            
            throw refusal(errors.first ?? "its settings, the permission's among them, turn hooks off")
        }
        
        return hooks
    }
    
    /// What codex's app server answers. It drops a question whose asker closes
    /// stdin, so stdin stays open and the answer is what ends it.
    private func ask(
        under arguments: [String]
    ) async throws -> (userAgent: String?, answer: JSONValue?, detail: String) {
        let questions: [JSONValue] = [
            [
                "id": 1,
                "method": "initialize",
                "params": ["clientInfo": ["name": "forge", "title": .null, "version": "1"], "capabilities": .null]
            ],
            ["method": "initialized"],
            ["id": .int(Self.answerID), "method": "hooks/list", "params": [:]]
        ]
        let terminator = SubprocessTerminator()
        let result = try await Subprocess.run(
            executable: executable,
            arguments: agentArguments + arguments + ["app-server"],
            cwd: configuration.workingDirectory,
            environment: configuration.environment,
            stdin: try questions.map { question in try question.text() + "\n" }.joined(),
            keepsStdinOpen: true,
            terminator: terminator,
            onStdoutLine: { frame, _ in
                if Self.message(frame)?["id"]?.intValue == Self.answerID { terminator.terminate() }
            }
        )
        
        try Task.checkCancellation()
        
        let messages = Lines.nonEmpty(result.stdout).compactMap { line in Self.message(Data(line.utf8)) }
        
        return (
            messages.lazy.compactMap { message in message["result"]?["userAgent"]?.stringValue }.first,
            messages.first { message in message["id"]?.intValue == Self.answerID },
            CodexBackend.failureDetail(stderr: result.stderr, stdout: result.stdout)
        )
    }
    
    private func refusal(_ reason: String) -> BackendHookUnsupported {
        BackendHookUnsupported("codex would not run the hooks a tool handler needs: \(reason)")
    }
}
