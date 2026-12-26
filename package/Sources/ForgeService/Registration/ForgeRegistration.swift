//
//  ForgeRegistration.swift
//  ForgeService
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// A running `forge service register`: a frame comes in as a line, and an
/// acknowledgement goes out as one. It ends as this process does, since its
/// standard input closes then.
final class ForgeRegistration {
    // MARK: - Property
    private let input = Pipe()
    private let output = Pipe()
    private var received = Data()
    /// How much of `received` is known to hold no newline.
    private var searched = 0
    
    // MARK: - Initializer
    init(
        service: String,
        schema: String,
        forge: ForgeExecutable = ForgeExecutable()
    ) throws {
        let process = forge.process([
            "service", "register", service, "--schema", schema
        ])
        process.standardInput = input
        process.standardOutput = output
        
        try process.run()
        
        // A write to a forge that has left fails instead of ending this process.
        // A child inherits what is ignored, so it is set once forge has started.
        signal(SIGPIPE, SIG_IGN)
    }
    
    // MARK: - Public
    /// Waits for the next line, nil once forge has left.
    func readLine() -> Data? {
        while true {
            if let newline = received[(received.startIndex + searched)...].firstIndex(of: 0x0a) {
                let line = Data(received[..<newline])
                
                received = Data(received[(newline + 1)...])
                searched = 0
                
                return line
            }
            
            searched = received.count
            
            let chunk = output.fileHandleForReading.availableData
            
            guard !chunk.isEmpty else { return nil }
            
            received.append(chunk)
        }
    }
    
    func write(line: Data) throws {
        try input.fileHandleForWriting.write(contentsOf: line + [0x0a])
    }
    
    // MARK: - Private
}
