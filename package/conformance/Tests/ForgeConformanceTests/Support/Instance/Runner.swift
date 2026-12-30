//
//  Runner.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// Asks cases of instances of their own, as many at once as the machine has
/// processors.
final class Runner: Sendable {
    // MARK: - Property
    private static let patience = 20.0
    
    private let queue: OperationQueue
    
    // MARK: - Initializer
    init() {
        self.queue = OperationQueue()
        self.queue.maxConcurrentOperationCount = ProcessInfo.processInfo.activeProcessorCount
    }
    
    // MARK: - Public
    /// How the instance does not do as the case says, or null where it does.
    func difference(from sut: Case) async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            queue.addOperation {
                continuation.resume(with: Result { try Self.ask(sut) })
            }
        }
    }
    
    // MARK: - Private
    private static func ask(_ sut: Case) throws -> String? {
        let instance = try Instance(sut.setting)
        var channels: [String: any Channel] = [:]
        var kept = instance.words
        
        defer {
            channels.values.forEach { channel in channel.close() }
            instance.tearDown()
        }
        
        for (index, step) in sut.steps.enumerated() {
            do {
                let difference = try settle(step, on: instance, channels: &channels, kept: &kept)
                
                if let difference { return "step \(index + 1): \(difference)" }
            } catch {
                return "step \(index + 1): \(error)"
            }
        }
        
        return nil
    }
    
    /// Does the step, again and again for as long as it has patience for.
    private static func settle(
        _ step: Step,
        on instance: Instance,
        channels: inout [String: any Channel],
        kept: inout [String: Value]
    ) throws -> String? {
        let deadline = Date(timeIntervalSinceNow: step.patience ?? 0)
        
        while true {
            let answer = try answer(to: step, on: instance, channels: &channels, kept: kept)
            let difference = step.expectation?.difference(of: answer, kept: kept)
            
            if difference == nil {
                for (name, path) in step.kept {
                    guard let value = answer?.value(at: path) else { return "nothing is at `\(path)` to keep" }
                    
                    kept[name] = value
                }
                
                return nil
            }
            
            guard Date() < deadline else { return difference }
            
            usleep(20_000)
        }
    }
    
    private static func answer(
        to step: Step,
        on instance: Instance,
        channels: inout [String: any Channel],
        kept: [String: Value]
    ) throws -> Value? {
        let token = switch step.speaker {
        case .admin: Optional(instance.token)
        case .nobody: String?.none
        case let .token(token): token.filled(with: kept)
        }
        
        switch step.action {
        case let .call(method, parameters):
            guard case var .fields(fields) = parameters.filled(with: kept) else {
                throw ConformanceError("`params` is a mapping")
            }
            
            if let token { fields["token"] = .text(token) }
            
            let request = Value.fields(["id": .text("case"), "method": .text(method), "params": .fields(fields)])
            
            return try say(request.json, on: instance, step: step, channels: &channels)
        
        case let .send(line):
            return try say(line.filled(with: kept), on: instance, step: step, channels: &channels)
        
        case let .run(arguments, input):
            let process = instance.command(arguments.map { argument in argument.filled(with: kept) }, token: token)
            
            if let name = step.opened {
                channels[name] = try Command(process)
                
                return nil
            }
            
            return try Output(of: process, input: input.filled(with: kept), within: patience).value
        
        case let .from(name, isSeeking):
            let lines = try channel(name, in: channels).lines
            
            while true {
                let line = try lines.next(within: patience).map(Value.init(line:))
                
                guard isSeeking, line != nil, step.expectation?.difference(of: line, kept: kept) != nil else {
                    return line
                }
            }
        
        case let .tell(name, line):
            try channel(name, in: channels).tell(line.filled(with: kept))
            
            return nil
        
        case let .close(name):
            try channel(name, in: channels).close()
            channels[name] = nil
            
            return nil
        
        case let .read(path):
            return instance.read(path.filled(with: kept))
        
        case let .write(files):
            try instance.write(files)
            
            return nil
        
        case let .restart(isKilled):
            try instance.restart(killed: isKilled)
            
            return nil
        }
    }
    
    private static func say(
        _ line: String,
        on instance: Instance,
        step: Step,
        channels: inout [String: any Channel]
    ) throws -> Value? {
        let connection = try instance.connect()
        
        defer { if step.opened == nil { connection.close() } }
        
        try connection.tell(line)
        
        if let name = step.opened { channels[name] = connection }
        
        return try connection.lines.next(within: patience).map(Value.init(line:))
    }
    
    private static func channel(_ name: String, in channels: [String: any Channel]) throws -> any Channel {
        guard let channel = channels[name] else { throw ConformanceError("nothing is open under `\(name)`") }
        
        return channel
    }
}
