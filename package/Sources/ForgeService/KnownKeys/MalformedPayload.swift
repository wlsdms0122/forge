//
//  MalformedPayload.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

/// A payload that is not one the service takes. Thrown while a request decodes,
/// it is the answer the caller gets.
public struct MalformedPayload: Error, Equatable, CustomStringConvertible {
    // MARK: - Property
    private let reason: String
    
    public var description: String { "malformed payload: \(reason)" }
    
    // MARK: - Initializer
    public init(_ reason: String) {
        self.reason = reason
    }
    
    // MARK: - Public
    // MARK: - Private
}
