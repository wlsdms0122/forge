//
//  ServiceHost.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

import Foundation

/// Registers a service with forge, takes the lines forge hands over and gives
/// those that answer them.
public struct ServiceHost<Hosted: Service> {
    // MARK: - Property
    var service: Hosted
    
    // MARK: - Initializer
    public init(_ service: Hosted) {
        self.service = service
    }
    
    // MARK: - Public
    /// Runs until forge leaves or the service throws. The daemon that supervises
    /// this process starts it again.
    public mutating func run() throws -> Never {
        let registration = try ForgeRegistration(service: Hosted.name, schema: Hosted.schema)
        
        while let line = registration.lines.readLine() {
            for answer in try take(line: line) { try registration.write(line: answer) }
        }
        
        throw ForgeLeft(service: Hosted.name)
    }
    
    mutating func take(line: Data) throws -> [Data] {
        try answers(to: try frame(from: line))
    }
    
    func frame(from line: Data) throws -> Frame<Hosted.Request> {
        try Wire().value(Frame<Hosted.Request>.self, from: line)
    }
    
    mutating func answers(to frame: Frame<Hosted.Request>) throws -> [Data] {
        try replies(to: frame).flatMap { reply in try Acknowledgement(reply).lines }
    }
    
    // MARK: - Private
    private mutating func replies(to frame: Frame<Hosted.Request>) throws -> [Reply] {
        switch frame {
        case let .message(id, .success(message)):
            try service.take(message.request, as: id, from: message.sender)
        
        case let .message(id, .failure(error)):
            [Reply(to: [id], error: malformed(error).description)]
        
        case let .cancellation(id):
            try service.cancel(id)
        
        case .unknown:
            []
        }
    }
    
    private func malformed(_ error: any Error) -> MalformedPayload {
        if let malformed = error as? MalformedPayload { return malformed }
        
        guard let error = error as? DecodingError else { return MalformedPayload("\(error)") }
        
        switch error {
        case let .keyNotFound(key, context):
            return MalformedPayload("\(place(context.codingPath + [key])) is missing")
        
        case let .typeMismatch(_, context), let .valueNotFound(_, context), let .dataCorrupted(context):
            return MalformedPayload("\(place(context.codingPath)): \(context.debugDescription)")
        
        @unknown default:
            return MalformedPayload("\(error)")
        }
    }
    
    private func place(_ path: [any CodingKey]) -> String {
        "'\(path.map(\.stringValue).joined(separator: "."))'"
    }
}
