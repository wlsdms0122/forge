//
//  ProviderProbe.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Runs status probe commands with a hard timeout and sanitizes failure text.
enum ProviderProbe {
    private enum RaceOutcome: Sendable {
        case completed(SubprocessResult)
        case timedOut
    }
    
    // MARK: - Property
    static let defaultTimeout: Duration = .seconds(10)
    
    private static let messageLimit = 200
    
    // MARK: - Initializer
    // MARK: - Public
    /// Runs a probe command, terminating its process group if it exceeds `timeout`.
    static func run(
        executable: String,
        arguments: [String],
        timeout: Duration = defaultTimeout
    ) async throws -> SubprocessResult {
        try await withThrowingTaskGroup(of: RaceOutcome.self) { group in
            group.addTask {
                .completed(
                    try await Subprocess.run(
                        executable: executable,
                        arguments: arguments,
                        cwd: nil,
                        environment: nil
                    )
                )
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                
                return .timedOut
            }
            
            defer { group.cancelAll() }
            
            guard let first = try await group.next() else {
                throw ProviderProbeError(code: .failed, message: "command finished without a result")
            }
            
            switch first {
            case let .completed(result):
                return result
            
            case .timedOut:
                group.cancelAll()
                
                throw ProviderProbeError(code: .timeout, message: timeoutMessage(timeout))
            }
        }
    }
    
    /// Probes an executable's presence and version number via `--version`.
    static func probeVersion(
        executable: String,
        arguments: [String] = ["--version"],
        timeout: Duration = defaultTimeout,
        now: Date = Date()
    ) async throws -> BackendInstallation {
        let result = try await run(executable: executable, arguments: arguments, timeout: timeout)
        
        if result.exitCode == 127 {
            return BackendInstallation(installed: false, version: nil, observedAt: now)
        }
        
        guard result.exitCode == 0 else {
            throw ProviderProbeError(
                code: .failed,
                message: failureMessage(exitCode: result.exitCode, stderr: result.stderr)
            )
        }
        
        guard let version = versionNumber(in: result.stdout) else {
            throw ProviderProbeError(code: .unreadable, message: "version output is not readable")
        }
        
        return BackendInstallation(installed: true, version: version, observedAt: now)
    }
    
    /// Extracts the leading version number token from the first non-empty line.
    static func versionNumber(in output: String) -> String? {
        guard let line = Lines.nonEmpty(output).first else { return nil }
        
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"\d+\.\d+(?:\.\d+)*(?:-[0-9A-Za-z.-]+)?"#
        
        guard let range = trimmed.range(of: pattern, options: .regularExpression) else { return nil }
        
        return String(trimmed[range])
    }
    
    /// First non-empty line of stderr with email addresses redacted and JSON omitted.
    static func failureMessage(exitCode: Int32, stderr: String) -> String {
        message(stderr, fallback: "exit \(exitCode)")
    }
    
    /// First sanitized non-empty candidate, or `fallback` when none yields text.
    static func message(_ candidates: String?..., fallback: String) -> String {
        candidates.lazy.compactMap { candidate in candidate.flatMap(sanitize) }.first ?? fallback
    }
    
    /// Keeps only the first non-empty line, strips JSON payloads, and redacts emails.
    static func sanitize(_ text: String) -> String? {
        guard let raw = Lines.nonEmpty(text).first else { return nil }
        
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") { return nil }
        
        let redacted = trimmed.replacingOccurrences(
            of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
            with: "<redacted>",
            options: .regularExpression
        )
        
        return String(redacted.prefix(messageLimit))
    }
    
    // MARK: - Private
    private static func timeoutMessage(_ timeout: Duration) -> String {
        let seconds = timeout.components.seconds
        
        return seconds > 0 ? "timed out after \(seconds)s" : "timed out"
    }
}
