//
//  Command.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// A command of the binary that runs on, telling lines on its standard output.
final class Command: Channel {
    // MARK: - Property
    let lines: LineReader
    
    private let process: Process
    private let input = Pipe()
    private let output = Pipe()
    
    // MARK: - Initializer
    init(_ process: Process) throws {
        self.process = process
        self.lines = LineReader(output.fileHandleForReading.fileDescriptor)
        
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
    
    // MARK: - Public
    func tell(_ line: String) throws {
        try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
    }
    
    func close() {
        try? input.fileHandleForWriting.close()
        process.terminate()
        process.waitUntilExit()
    }
    
    // MARK: - Private
}
