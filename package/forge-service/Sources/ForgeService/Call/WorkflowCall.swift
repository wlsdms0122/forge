//
//  WorkflowCall.swift
//  ForgeService
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// One `forge workflow dispatch`, waited for until the run ends or patience does.
/// The run goes on past that: it is streamed, and a stream that closes ends none.
public struct WorkflowCall {
    /// A line of the stream. The last is of the kind `workflow.result`.
    private struct Line<Output: Decodable>: Decodable {
        // MARK: - Property
        let result: Outcome<Output>
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    /// What forge tells of a run that ended.
    private struct Outcome<Output: Decodable>: Decodable {
        struct Failure: Decodable {
            // MARK: - Property
            let message: String
            
            // MARK: - Initializer
            // MARK: - Public
            // MARK: - Private
        }
        
        // MARK: - Property
        /// Left out where the run failed.
        let output: Output?
        let error: Failure?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    private let path: String
    private let forge: ForgeExecutable
    /// In seconds.
    private let patience: Int
    
    // MARK: - Initializer
    public init(of path: String, patience: Int) {
        self.init(of: path, patience: patience, by: ForgeExecutable())
    }
    
    init(of path: String, patience: Int, by forge: ForgeExecutable) {
        self.path = path
        self.patience = patience
        self.forge = forge
    }
    
    // MARK: - Public
    /// What the run answered.
    public func callAsFunction<Output: Decodable>(as type: Output.Type) throws(WorkflowCallFailed) -> Output {
        do {
            let outcome = try Wire().value(Line<Output>.self, from: try lastLine()).result
            
            guard let output = outcome.output else {
                throw WorkflowCallFailed(reason: outcome.error?.message ?? "\(path) answered nothing")
            }
            
            return output
        } catch let failure as WorkflowCallFailed {
            throw failure
        } catch {
            throw WorkflowCallFailed(reason: "\(path): \(error)")
        }
    }
    
    // MARK: - Private
    private func lastLine() throws -> Data {
        let output = Pipe()
        let error = Pipe()
        let process = forge.process(["workflow", "dispatch", "--stream", "--", path])
        process.standardOutput = output
        process.standardError = error
        
        try process.run()
        
        let end = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(patience), execute: end)
        
        // A refusal is a line or two, which the pipe holds until it is read.
        let result = output.fileHandleForReading.readDataToEndOfFile()
        let said = String(decoding: error.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        
        process.waitUntilExit()
        end.cancel()
        
        guard process.terminationReason == .exit else {
            throw WorkflowCallFailed(reason: "\(path) had not ended after \(patience) seconds, and goes on")
        }
        
        guard process.terminationStatus == 0 else {
            throw WorkflowCallFailed(reason: said.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        
        return result.split(separator: UInt8(ascii: "\n")).last.map { line in Data(line) } ?? Data()
    }
}
