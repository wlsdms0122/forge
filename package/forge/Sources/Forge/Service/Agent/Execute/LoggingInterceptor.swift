//
//  LoggingInterceptor.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct LoggingInterceptor: PreInterceptor, PostInterceptor, ErrorInterceptor {
    // MARK: - Property
    private static let category = "agent"
    private static let userPreviewLimit = 2000
    
    let name = "logging"
    
    private let log: Log
    
    // MARK: - Initializer
    init(log: Log = .shared) {
        self.log = log
    }
    
    // MARK: - Public
    func before(_ invocation: AgentInvocation) async throws -> AgentInvocation {
        let model = invocation.agent.model
        let previewSource = invocation.loggedPrompt ?? invocation.prompt
        var payload: [String: Any] = [
            "id": invocation.id,
            "model": model?.displayName as Any? ?? NSNull(),
            "model_resolution": Self.modelResolution(model),
            "user_len": invocation.prompt.count,
            "cwd": invocation.agent.workingDirectory as Any? ?? NSNull()
        ]
        
        if !invocation.isSummaryRequest {
            payload["user_preview"] = String(previewSource.prefix(Self.userPreviewLimit))
        }
        
        if let effort = invocation.agent.effort { payload["effort"] = effort }
        
        if !invocation.attachments.isEmpty {
            payload["attachments"] = invocation.attachments.map { attachment -> [String: Any] in
                ["path": attachment.path, "kind": attachment.kind.rawValue, "size": attachment.data.count]
            }
        }
        
        for (key, value) in Self.forgeContext() { payload[key] = value }
        
        await log.append(
            "agent.request",
            LogPayload(payload),
            category: Self.category
        )
        
        return invocation
    }
    
    func after(_ invocation: AgentInvocation, _ response: BackendResponse) async {
        let model = invocation.agent.model
        let forge = Self.forgeContext()
        
        var responsePayload: [String: Any] = [
            "id": invocation.id,
            "model": model?.displayName as Any? ?? NSNull(),
            "model_resolution": Self.modelResolution(model),
            "duration_ms": response.durationMs,
            "stdout_len": response.stdoutLength,
            "tool_calls": response.toolEvents.count,
            "usage": response.usage?.asDictionary as Any? ?? NSNull()
        ]
        
        if !invocation.isSummaryRequest {
            responsePayload["stdout_preview"] = String(response.text.prefix(AgentEventLog.responsePreviewLimit))
        }
        
        if let effort = invocation.agent.effort { responsePayload["effort"] = effort }
        
        if let contextTokens = response.contextTokens { responsePayload["context_tokens"] = contextTokens }
        if response.isCompacted { responsePayload["compacted"] = true }
        if response.isCleared { responsePayload["cleared"] = true }
        
        for (key, value) in forge { responsePayload[key] = value }
        
        await log.append(
            "agent.response",
            LogPayload(responsePayload),
            level: .default,
            category: Self.category
        )
    }
    
    func onError(_ invocation: AgentInvocation, _ error: any Error) async -> ErrorAction {
        let model = invocation.agent.model
        let resolvedModel = model?.displayName ?? "default"
        let stage: String
        
        switch error {
        case is BackendTimeout:
            stage = "timeout"
        
        case is CancellationError:
            stage = "cancelled"
        
        case let nonzeroExit as BackendNonzeroExit:
            stage = "nonzero_exit"
            
            let detail = invocation.isSummaryRequest
                ? "model=\(resolvedModel) exit=\(nonzeroExit.exitCode)\nSTDERR:\n\(nonzeroExit.stderr)"
                : "model=\(resolvedModel) exit=\(nonzeroExit.exitCode)"
                    + "\nSTDERR:\n\(nonzeroExit.stderr)\nSTDOUT:\n\(nonzeroExit.stdout)"
            
            await log.appendError(
                "agent.nonzero_exit",
                detail,
                category: Self.category
            )
        
        default:
            stage = "other"
        }
        
        var payload: [String: Any] = [
            "id": invocation.id,
            "model": model?.displayName as Any? ?? NSNull(),
            "model_resolution": Self.modelResolution(model),
            "stage": stage,
            "error_type": String(describing: type(of: error))
        ]
        
        if let effort = invocation.agent.effort { payload["effort"] = effort }
        
        if let forgeError = error as? ForgeError { payload["message"] = forgeError.message }
        
        for (key, value) in Self.forgeContext() { payload[key] = value }
        
        var errorObject: [String: Any] = [
            "type": String(describing: type(of: error)),
            "stage": stage
        ]
        
        if let forgeError = error as? ForgeError { errorObject["message"] = forgeError.message }
        
        if let nonzeroExit = error as? BackendNonzeroExit {
            payload["exit_code"] = Int(nonzeroExit.exitCode)
            
            let stderrPreview = String(
                nonzeroExit.stderr
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .prefix(300)
            )
            payload["stderr_preview"] = stderrPreview
            errorObject["exit_code"] = Int(nonzeroExit.exitCode)
            errorObject["stderr_preview"] = stderrPreview
            
            if !invocation.isSummaryRequest && stderrPreview.isEmpty {
                let tail = Diagnostics.stdoutTail(nonzeroExit.stdout)
                
                if !tail.isEmpty {
                    payload["stdout_tail"] = tail
                    errorObject["stdout_tail"] = tail
                }
            }
        }
        
        await log.append(
            "agent.error",
            LogPayload(payload),
            level: .error,
            category: Self.category,
            error: errorObject
        )
        
        if error is BackendTimeout {
            await log.appendError(
                "agent.timeout",
                "model=\(resolvedModel)",
                category: Self.category
            )
        }
        
        return .propagate
    }
    
    // MARK: - Private
    private static func forgeContext() -> [String: Any] {
        LogContext.metadata?.dict ?? [:]
    }
    
    private static func modelResolution(_ model: ModelReference?) -> String {
        (model?.isBackendDefault ?? true) ? "backend_default" : "specific"
    }
}
