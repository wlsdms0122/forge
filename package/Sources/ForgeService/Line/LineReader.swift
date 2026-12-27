//
//  LineReader.swift
//  ForgeService
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// The lines that come out of a pipe.
final class LineReader {
    // MARK: - Property
    private let handle: FileHandle
    private var received = Data()
    /// How much of `received` is known to hold no newline.
    private var searched = 0
    
    var fileDescriptor: Int32 { handle.fileDescriptor }
    
    // MARK: - Initializer
    init(_ handle: FileHandle) {
        self.handle = handle
    }
    
    // MARK: - Public
    /// Waits for the next line, nil once the pipe has ended.
    func readLine() -> Data? {
        while true {
            if let line = takeLine() { return line }
            
            guard receive() else { return nil }
        }
    }
    
    /// The lines received already.
    func takeLines() -> [Data] {
        var lines: [Data] = []
        
        while let line = takeLine() { lines.append(line) }
        
        return lines
    }
    
    /// Waits for more to come in, false once the pipe has ended.
    func receive() -> Bool {
        // The host's loop has no pool of its own, and would keep every chunk.
        let chunk = autoreleasepool { handle.availableData }
        
        received.append(chunk)
        
        return !chunk.isEmpty
    }
    
    func close() {
        try? handle.close()
    }
    
    // MARK: - Private
    private func takeLine() -> Data? {
        guard let newline = received[(received.startIndex + searched)...].firstIndex(of: 0x0a) else {
            searched = received.count
            
            return nil
        }
        
        let line = Data(received[..<newline])
        
        received = Data(received[(newline + 1)...])
        searched = 0
        
        return line
    }
}
