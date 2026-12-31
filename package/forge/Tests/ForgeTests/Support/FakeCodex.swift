//
//  FakeCodex.swift
//  ForgeTests
//
//  Created by JSilver on 11/23/26.
//

import Foundation

/// A codex executable that answers every turn and keeps what each was called
/// with. A turn that resumes no thread starts `thread-<n>`, and the usage it
/// reports grows by ten input tokens a call, as a thread's total does. A resume
/// of a thread it lost fails the way codex does, with nothing on stdout. Where
/// `CODEX_HOME` is set, the thread's rollout there takes a `token_count` a call
/// whose last call held a hundred input tokens a call. As an `app-server` it
/// tells of the hooks its arguments declare, trusted where they hand it back
/// the hashes it gave, and drops a question whose asker closes stdin.
struct FakeCodex {
    enum HookAnswer: String {
        case trusting
        /// Hooks are turned off, so there are none.
        case off
        /// No hash makes it trust one.
        case distrusting
        /// Its configuration does not parse, which it says beside no hooks.
        case misconfigured
        /// It takes one of the arguments for a mistake.
        case refusing
    }
    
    struct Call: Equatable {
        // MARK: - Property
        let arguments: [String]
        let prompt: String
        /// Value of `FORGE_HOOK` in the process environment, or nil when unset.
        let hookVariable: String?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let directory: URL
    
    var executable: URL { directory.appendingPathComponent("fakecodex") }
    
    // MARK: - Initializer
    init(version: String = "0.179.0", hooks: HookAnswer = .trusting, holdsTurns: Bool = false) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fake-codex-\(UUID().uuidString)")
        
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        
        let script = #"""
            #!/bin/sh
            home=$(dirname "$0")
            if [ "$1" = "--version" ]; then
              printf 'codex-cli %s\n' "$(cat "$home/version")"
              exit 0
            fi
            for argument in "$@"; do last=$argument; done
            if [ "$last" = app-server ]; then
              asked=$(($(cat "$home/questions" 2>/dev/null || echo 0) + 1))
              echo "$asked" > "$home/questions"
              printf '%s\n' "$@" > "$home/question.$asked"
              answer=$(cat "$home/hooks")
              if [ "$answer" = refusing ]; then
                echo "error: unexpected argument '--profile' found" >&2
                exit 2
              fi
              trust=untrusted
              for argument in "$@"; do
                case "$argument" in
                  hooks.PreToolUse=*) command=$(printf '%s' "$argument" | sed 's/.*command=\(".*"\),timeout=.*/\1/') ;;
                  hooks.state=*sha256:pre*sha256:post*) [ "$answer" = trusting ] && trust=trusted || trust=modified ;;
                esac
              done
              hook() {
                printf '{"key":"/<session-flags>/config.toml:%s:0:0","eventName":"%s","handlerType":"command","command":%s,"source":"sessionFlags","enabled":true,"currentHash":"sha256:%s","trustStatus":"%s"}' "$1" "$2" "$command" "$3" "$trust"
              }
              while read -r line; do
                case "$line" in
                  *'"method":"initialize"'*)
                    echo "{\"id\":1,\"result\":{\"userAgent\":\"forge/$(cat "$home/version") (Mac OS 27.2.1; arm64) unknown (forge; 1)\"}}" ;;
                  *'"method":"hooks/list"'*)
                    case "$answer" in
                      off) echo '{"id":2,"result":{"data":[{"cwd":"/","hooks":[],"warnings":[],"errors":[]}]}}' ;;
                      misconfigured) echo '{"id":2,"result":{"data":[{"cwd":"/","hooks":[],"warnings":[],"errors":[{"path":"/","message":"config.toml:1:9: string values must be quoted"}]}]}}' ;;
                      *) echo "{\"id\":2,\"result\":{\"data\":[{\"cwd\":\"/\",\"hooks\":[$(hook pre_tool_use preToolUse pre),$(hook post_tool_use postToolUse post)],\"warnings\":[],\"errors\":[]}]}}" ;;
                    esac ;;
                esac
              done
              exit 0
            fi
            call=$(($(cat "$home/calls" 2>/dev/null || echo 0) + 1))
            echo "$call" > "$home/calls"
            printf '%s\n' "$@" > "$home/arguments.$call"
            if [ "${FORGE_HOOK+x}" = x ]; then printf '%s' "$FORGE_HOOK" > "$home/hook.$call"; fi
            image=0
            before=
            for argument in "$@"; do
              if [ "$before" = --image ]; then
                image=$((image + 1))
                cp "$argument" "$home/image.$call.$image"
                stat -f '%Lp' "$(dirname "$argument")" "$argument" > "$home/modes.$call.$image"
              fi
              before=$argument
            done
            cat > "$home/prompt.$call"
            if [ -e "$home/holds" ]; then exec sleep 60; fi
            thread=
            for argument in "$@"; do
              case "$argument" in thread-*) thread=$argument ;; esac
            done
            if [ -n "$thread" ] && grep -qx "$thread" "$home/lost" 2>/dev/null; then
              echo "Error: thread/resume: thread/resume failed: no rollout found for thread id $thread (code -32600)" >&2
              exit 1
            fi
            if [ -z "$thread" ]; then
              started=$(($(cat "$home/threads" 2>/dev/null || echo 0) + 1))
              echo "$started" > "$home/threads"
              thread="thread-$started"
            fi
            if [ -n "$CODEX_HOME" ]; then
              mkdir -p "$CODEX_HOME/sessions/2026/11/23"
              echo "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"last_token_usage\":{\"input_tokens\":$((call * 100)),\"output_tokens\":$call}}}}" \
                >> "$CODEX_HOME/sessions/2026/11/23/rollout-2026-11-23T15-11-24-$thread.jsonl"
              echo "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\"}}" \
                >> "$CODEX_HOME/sessions/2026/11/23/rollout-2026-11-23T15-11-24-$thread.jsonl"
            fi
            echo "{\"type\":\"thread.started\",\"thread_id\":\"$thread\"}"
            echo "{\"type\":\"item.completed\",\"item\":{\"id\":\"a\",\"type\":\"agent_message\",\"text\":\"answer $call\"}}"
            echo "{\"type\":\"turn.completed\",\"usage\":{\"input_tokens\":$((call * 10)),\"output_tokens\":$call}}"
            """#
        
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        try write(version, to: "version")
        try write(hooks.rawValue, to: "hooks")
        
        if holdsTurns { try write("", to: "holds") }
    }
    
    // MARK: - Public
    func calls() throws -> [Call] {
        let count = Int((try? read("calls"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        
        return try (1...max(count, 1)).prefix(count).map { call in
            Call(
                arguments: try read("arguments.\(call)").split(separator: "\n").map(String.init),
                prompt: try read("prompt.\(call)"),
                hookVariable: try? read("hook.\(call)")
            )
        }
    }
    
    /// What each image a call was handed held, and the modes of its folder and of itself, as the call saw them.
    func images(of call: Int) throws -> [(data: Data, modes: [String])] {
        var images: [(data: Data, modes: [String])] = []
        
        while let data = try? Data(contentsOf: directory.appendingPathComponent("image.\(call).\(images.count + 1)")) {
            let modes = try read("modes.\(call).\(images.count + 1)").split(separator: "\n").map(String.init)
            
            images.append((data, modes))
        }
        
        return images
    }
    
    /// The arguments of each question it was asked as an app server.
    func questions() throws -> [[String]] {
        let count = Int((try? read("questions"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        
        return try (1...max(count, 1)).prefix(count).map { question in
            try read("question.\(question)").split(separator: "\n").map(String.init)
        }
    }
    
    /// The turn it holds, once it was called with one.
    func heldTurn() async throws -> Call {
        while !FileManager.default.fileExists(atPath: directory.appendingPathComponent("prompt.1").path) {
            try await Task.sleep(for: .milliseconds(20))
        }
        
        return try calls()[0]
    }
    
    func lose(_ thread: String) throws {
        let lost = (try? read("lost")) ?? ""
        
        try write(lost + thread + "\n", to: "lost")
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
