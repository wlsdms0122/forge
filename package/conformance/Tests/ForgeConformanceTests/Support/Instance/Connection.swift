//
//  Connection.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// A connection to the socket of a daemon.
final class Connection: Channel {
    // MARK: - Property
    let lines: LineReader
    
    private let descriptor: Int32
    
    // MARK: - Initializer
    init(to path: String) throws {
        self.descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        self.lines = LineReader(descriptor)
        
        var isOn: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &isOn, socklen_t(MemoryLayout<Int32>.size))
        
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { bytes in
            bytes.copyBytes(from: path.utf8.prefix(bytes.count - 1))
        }
        
        let status = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer in
                connect(descriptor, pointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        
        guard status == 0 else {
            Darwin.close(descriptor)
            
            throw ConformanceError("no daemon answers at \(path)")
        }
    }
    
    // MARK: - Public
    func tell(_ line: String) throws {
        let data = Data((line + "\n").utf8)
        var sent = 0
        
        while sent < data.count {
            let count = data.withUnsafeBytes { bytes in
                write(descriptor, bytes.baseAddress! + sent, data.count - sent)
            }
            
            guard count > 0 else { throw ConformanceError("the daemon closed the connection") }
            
            sent += count
        }
    }
    
    func close() {
        Darwin.close(descriptor)
    }
    
    // MARK: - Private
}
