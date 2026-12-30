//
//  LineBuffer.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

package struct LineBuffer: Sendable {
    // MARK: - Property
    private var buffer: Data = Data()
    /// How many bytes at the head of the buffer are known to hold no newline.
    private var searched = 0
    
    // MARK: - Initializer
    package init() {}
    
    // MARK: - Public
    package mutating func append(_ chunk: Data) -> [Data] {
        buffer.append(chunk)
        
        var lines: [Data] = []
        var start = 0
        
        while let end = buffer.withUnsafeBytes({ bytes in bytes[(start + searched)...].firstIndex(of: 0x0a) }) {
            let line = buffer.dropFirst(start).prefix(end - start)
            
            lines.append(Data(line.last == 0x0d ? line.dropLast() : line))
            start = end + 1
            searched = 0
        }
        
        // `removeFirst` moves the start of a `Data` and keeps what is before it, for as long as
        // the connection lives.
        if start > 0 { buffer = Data(buffer.dropFirst(start)) }
        
        searched = buffer.count
        
        return lines
    }
    
    // MARK: - Private
}
