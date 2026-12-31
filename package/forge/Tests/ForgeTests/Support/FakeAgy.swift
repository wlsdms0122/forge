//
//  FakeAgy.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

import Foundation
import Testing

/// An agy executable that answers every turn as agy 1.6.5 does and keeps what
/// each was called with. A turn that resumes nothing opens `conversation-<n>`,
/// and what it reads grows by ten tokens a call. `/compact` compacts, and a
/// conversation it lost is refused. A turn may be given the steps it writes.
/// Asked for its hooks it tells of those in the folder it is given.
struct FakeAgy {
    enum HookAnswer: String {
        case enabled
        case disabled
        /// It holds none, as where the folder is not trusted.
        case none
        /// It does not know the question.
        case refusing
    }
    
    struct Call: Equatable {
        // MARK: - Property
        let arguments: [String]
        let input: String
        /// Each file of the folder it was given beside its own, by its path there.
        let files: [String]
        /// Value of `FORGE_HOOK` in the process environment, or nil when unset.
        let hookVariable: String?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let directory: URL
    
    var executable: URL { directory.appendingPathComponent("fakeagy") }
    
    // MARK: - Initializer
    init(
        version: String = "1.6.7",
        usageJSON: String? = nil,
        steps: [String]? = nil,
        hooks: HookAnswer = .enabled,
        holdsTurns: Bool = false
    ) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fake-agy-\(UUID().uuidString)")
        
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        
        let script = #"""
            #!/bin/sh
            home=$(dirname "$0")
            if [ "$1" = "--version" ]; then
              printf '%s\n' "$(cat "$home/version")"
              exit 0
            fi
            if [ "$1" = "usage" ]; then
              count=$(($(cat "$home/usage_calls" 2>/dev/null || echo 0) + 1))
              echo "$count" > "$home/usage_calls"
              if [ -e "$home/usage_hang" ]; then exec sleep 60; fi
              if [ -e "$home/usage_fail" ]; then cat "$home/usage_fail" >&2; exit 1; fi
              cat "$home/usage"
              exit 0
            fi
            if [ "$1 $2" = "--print /hooks" ]; then
              printf '%s\n' "$*" >> "$home/questions"
              if [ "${FORGE_HOOK+x}" = x ]; then printf '%s' "$FORGE_HOOK" > "$home/question_hook"; fi
              answer=$(cat "$home/hooks")
              for argument in "$@"; do
                [ "$before" = --add-dir ] && folder=$argument
                before=$argument
              done
              command=$(sed -n 's/.*"command":"answer=\$(\([^)]*\)).*/\1/p' "$folder/.agents/hooks.json" | head -1)
              hook() { printf 'forge\\t%s\\t%s\\t%s\\tcommand\\tanswer=$(%s)\\n' "$answer" "$1" "$2" "$command"; }
              case "$answer" in
                refusing) echo 'error: unknown command' >&2; exit 2 ;;
                none) printf '%s\n' '{"conversation_id":"","status":"SUCCESS","response":"No hooks"}' ;;
                *) printf '%s\n' "{\"conversation_id\":\"\",\"status\":\"SUCCESS\",\"response\":\"$(hook PreInvocation -)$(hook PreToolUse '*')$(hook PostToolUse '*')\"}" ;;
              esac
              exit 0
            fi
            call=$(($(cat "$home/calls" 2>/dev/null || echo 0) + 1))
            echo "$call" > "$home/calls"
            printf '%s\n' "$@" > "$home/arguments.$call"
            if [ "${FORGE_HOOK+x}" = x ]; then printf '%s' "$FORGE_HOOK" > "$home/hook.$call"; fi
            : > "$home/files.$call"
            conversation=
            agent=
            before=
            for argument in "$@"; do
              case "$before" in
                --conversation) conversation=$argument ;;
                --agent) agent=$argument ;;
                --add-dir) (cd "$argument" && find . -type f) >> "$home/files.$call" ;;
              esac
              before=$argument
            done
            echo $$ > "$home/process"
            cat > "$home/input.$call"
            if [ -n "$conversation" ] && grep -qx "$conversation" "$home/lost" 2>/dev/null; then
              printf '%s\n' "{\"event\":\"result\",\"result\":{\"conversation_id\":\"$conversation\",\"status\":\"ERROR\",\"response\":\"\",\"error\":\"conversation \\\"$conversation\\\" not found\",\"finished_reason\":\"error\"}}"
              echo "error: conversation \"$conversation\" not found" >&2
              exit 1
            fi
            if [ -z "$conversation" ]; then
              opened=$(($(cat "$home/opened" 2>/dev/null || echo 0) + 1))
              echo "$opened" > "$home/opened"
              conversation="conversation-$opened"
            fi
            printf '%s\n' "{\"event\":\"init\",\"conversation_id\":\"$conversation\",\"init\":{\"cwd\":\"/\",\"agent\":\"$agent\",\"tools\":[],\"permission_mode\":\"request-review\"}}"
            if [ -e "$home/holds" ]; then exec sleep 60; fi
            step() { printf '%s\n' "{\"event\":\"step_update\",\"step_update\":{\"conversation_id\":\"$conversation\",$1}}"; }
            step '"step_index":0,"state":"DONE","step_type":"user_input"'
            if [ -e "$home/steps" ]; then
              while read -r line; do step "$line"; done < "$home/steps"
            elif grep -q '"/compact"' "$home/input.$call"; then
              step "\"step_index\":1,\"state\":\"DONE\",\"step_type\":\"checkpoint\",\"usage\":{\"input_tokens\":$((call * 10)),\"output_tokens\":5,\"thinking_tokens\":1,\"cache_read_tokens\":100}"
            else
              step "\"step_index\":1,\"state\":\"ACTIVE\",\"step_type\":\"agent_response\",\"text_delta\":\"answer \""
              step "\"step_index\":1,\"state\":\"DONE\",\"step_type\":\"agent_response\",\"text_delta\":\"$call\\n\",\"usage\":{\"input_tokens\":$((call * 10)),\"output_tokens\":2,\"thinking_tokens\":1,\"cache_read_tokens\":100}"
            fi
            printf '%s\n' "{\"event\":\"result\",\"result\":{\"conversation_id\":\"$conversation\",\"status\":\"SUCCESS\",\"response\":\"\",\"usage\":{\"input_tokens\":9999}}}"
            """#
        
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        
        try write(version, to: "version")
        try write(usageJSON ?? Self.defaultUsageJSON, to: "usage")
        try write(hooks.rawValue, to: "hooks")
        
        if let steps { try write(steps.map { step in step + "\n" }.joined(), to: "steps") }
        if holdsTurns { try write("", to: "holds") }
    }
    
    // MARK: - Public
    static let defaultUsageJSON = #"{"conversation_id":"","status":"SUCCESS","response":"Gemini Models\tWeekly Limit Remaining\t92%\t2027-01-07T03:00:44Z\nGemini Models\tFive Hour Limit Remaining\t69%\t2026-12-31T08:00:44Z\nClaude and GPT models\tWeekly Limit Remaining\t100%\t\nClaude and GPT models\tFive Hour Limit Remaining\t100%\t\n","duration_seconds":0,"num_turns":0,"usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":0},"command":{"name":"usage","data":{"description":"Quota groups","groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.9169158,"reset_time":"2027-01-07T03:00:44Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.68873787,"reset_time":"2026-12-31T08:00:44Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":1},{"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1}]}]}}}"#
    
    func usageCalls() -> Int {
        Int((try? read("usage_calls"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
    }
    
    func setUsage(_ json: String) throws {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("usage_hang"))
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("usage_fail"))
        try write(json, to: "usage")
    }
    
    func hangUsage() throws {
        try write("", to: "usage_hang")
    }
    
    func failUsage(_ stderr: String) throws {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("usage_hang"))
        try write(stderr, to: "usage_fail")
    }
    func calls() throws -> [Call] {
        let count = Int((try? read("calls"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        
        return try (1...max(count, 1)).prefix(count).map { call in
            Call(
                arguments: try read("arguments.\(call)").split(separator: "\n").map(String.init),
                input: try read("input.\(call)"),
                files: try read("files.\(call)").split(separator: "\n").map(String.init).sorted(),
                hookVariable: try? read("hook.\(call)")
            )
        }
    }
    
    /// Value of `FORGE_HOOK` seen during `--print /hooks`, or nil when unset.
    func questionHookVariable() -> String? {
        try? read("question_hook")
    }
    
    /// The arguments of each time it was asked for its hooks.
    func questions() -> [String] {
        ((try? read("questions")) ?? "").split(separator: "\n").map(String.init)
    }
    
    /// Waits until a turn it holds was called.
    func heldTurn() async throws {
        while !FileManager.default.fileExists(atPath: directory.appendingPathComponent("input.1").path) {
            try await Task.sleep(for: .milliseconds(20))
        }
    }
    
    /// Whether the process of the last turn is there still.
    func isHoldingTurn() throws -> Bool {
        let process = try #require(pid_t(read("process").trimmingCharacters(in: .whitespacesAndNewlines)))
        
        return kill(process, 0) == 0
    }
    
    func lose(_ conversation: String) throws {
        try write(((try? read("lost")) ?? "") + conversation + "\n", to: "lost")
    }
    
    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
    
    // MARK: - Private
    private func write(_ text: String, to name: String) throws {
        try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    
    private func read(_ name: String) throws -> String {
        try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }
}
