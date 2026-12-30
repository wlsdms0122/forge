//
//  ServiceCall.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

import Foundation

/// One `forge service send` to a running service.
public struct ServiceCall {
    // MARK: - Property
    private let service: String
    private let forge: ForgeExecutable
    
    // MARK: - Initializer
    public init(to service: String) {
        self.service = service
        self.forge = ForgeExecutable()
    }
    
    // MARK: - Public
    /// What the service answered, as JSON.
    public func callAsFunction(_ payload: some Encodable) throws -> Data {
        let output = Pipe()
        let process = forge.process([
            "service", "send", service,
            "--payload", try argument(from: payload),
            "--json"
        ])
        process.standardOutput = output
        
        try process.run()
        
        let result = output.fileHandleForReading.readDataToEndOfFile()
        
        process.waitUntilExit()
        
        guard process.terminationStatus == 0 else {
            throw ServiceCallFailed(status: process.terminationStatus)
        }
        
        return result
    }
    
    public func callAsFunction<Value: Decodable>(
        _ payload: some Encodable,
        as type: Value.Type
    ) throws -> Value {
        try Wire().value(type, from: try self(payload))
    }
    
    /// `Process` decomposes the characters of an argument that have parts, such
    /// as Hangul syllables, so whatever is not ASCII is written as JSON escapes.
    func argument(from payload: some Encodable) throws -> String {
        let text = String(decoding: try Wire().data(from: payload), as: UTF8.self)
        
        return text.utf16
            .map { unit in
                unit < 0x80 ? String(UnicodeScalar(UInt8(unit))) : String(format: "\\u%04x", unit)
            }
            .joined()
    }
    
    // MARK: - Private
}
