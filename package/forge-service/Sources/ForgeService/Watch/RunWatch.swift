//
//  RunWatch.swift
//  ForgeService
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// A running `forge workflow watch` over every run.
final class RunWatch {
    // MARK: - Property
    private let process: Process
    let lines: LineReader
    /// The runs as they stood when the watch began: whatever ended before that
    /// is not among those that go.
    let runs: [Run]
    
    // MARK: - Initializer
    /// Waits for the first line. Nil where forge has left.
    init?(forge: ForgeExecutable = ForgeExecutable()) throws {
        let output = Pipe()
        
        self.process = forge.process(["workflow", "watch"])
        self.lines = LineReader(output.fileHandleForReading)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        
        try process.run()
        
        guard let line = lines.readLine() else { return nil }
        
        self.runs = try Wire().value(RunSnapshot.self, from: line).result.runs
    }
    
    // MARK: - Public
    /// The runs that ended, of the lines received already.
    func takeEnds() throws -> [Run] {
        try lines.takeLines()
            .map { line in try Wire().value(RunChange.self, from: line).run }
            .filter { run in run.end != nil }
    }
    
    // MARK: - Private
    deinit {
        lines.close()
        if process.isRunning { process.terminate() }
    }
}
