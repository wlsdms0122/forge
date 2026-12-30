//
//  Output.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// What a command that ended left: its exit status and what it wrote.
struct Output {
    // MARK: - Property
    let value: Value
    
    // MARK: - Initializer
    init(of process: Process, input: String, within seconds: Double) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "forge-command-\(UUID().uuidString)")
        
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        
        defer { try? FileManager.default.removeItem(at: folder) }
        
        let files = ["input", "output", "error"].map { name in folder.appending(path: name) }
        
        try Data(input.utf8).write(to: files[0])
        try Data().write(to: files[1])
        try Data().write(to: files[2])
        process.standardInput = try FileHandle(forReadingFrom: files[0])
        process.standardOutput = try FileHandle(forWritingTo: files[1])
        process.standardError = try FileHandle(forWritingTo: files[2])
        try process.run()
        
        let deadline = Date(timeIntervalSinceNow: seconds)
        
        while process.isRunning, Date() < deadline { usleep(2_000) }
        
        let hasEnded = !process.isRunning
        
        if !hasEnded { process.terminate() }
        
        process.waitUntilExit()
        
        let output = try String(contentsOf: files[1], encoding: .utf8)
        var fields: [String: Value] = [
            "exit": hasEnded ? .number(Double(process.terminationStatus)) : .null,
            "output": .text(output),
            "error": .text(try String(contentsOf: files[2], encoding: .utf8))
        ]
        
        // What the output is as JSON, where it is.
        fields["json"] = try? JSONDecoder().decode(Value.self, from: Data(output.utf8))
        self.value = .fields(fields)
    }
    
    // MARK: - Public
    // MARK: - Private
}
