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
    let lines: LineReader
    
    // MARK: - Initializer
    init(
        service: String,
        schema: String,
        forge: ForgeExecutable = ForgeExecutable()
    ) throws {
        self.lines = LineReader(output.fileHandleForReading)
        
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
    func write(line: Data) throws {
        try input.fileHandleForWriting.write(contentsOf: line + [0x0a])
    }
    
    // MARK: - Private
}
