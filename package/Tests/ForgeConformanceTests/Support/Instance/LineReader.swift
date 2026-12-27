//
//  LineReader.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// The lines another program writes, read one at a time and waited for no
/// longer than asked.
final class LineReader {
    // MARK: - Property
    private let descriptor: Int32
    private var held = Data()
    private var hasEnded = false
    
    // MARK: - Initializer
    init(_ descriptor: Int32) {
        self.descriptor = descriptor
    }
    
    // MARK: - Public
    /// The next line, or null once nothing more will come. Throws where neither
    /// happens in `seconds`.
    func next(within seconds: Double) throws -> String? {
        let deadline = Date(timeIntervalSinceNow: seconds)
        
        while true {
            if let end = held.firstIndex(of: UInt8(ascii: "\n")) {
                defer { held = Data(held[held.index(after: end)...]) }
                
                return String(decoding: held[..<end], as: UTF8.self)
            }
            
            if hasEnded { return nil }
            
            var waited = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let remaining = Int32(max(0, deadline.timeIntervalSinceNow * 1000))
            
            guard poll(&waited, 1, remaining) > 0 else {
                throw ConformanceError("no line came in \(seconds) seconds, and no end")
            }
            
            var buffer = [UInt8](repeating: 0, count: 65536)
            let count = read(descriptor, &buffer, buffer.count)
            
            if count > 0 { held.append(contentsOf: buffer[..<count]) } else { hasEnded = true }
        }
    }
    
    // MARK: - Private
}
