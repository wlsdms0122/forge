//
//  UnixSocketServer.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Darwin

actor UnixSocketServer {
    // MARK: - Property
    let path: String
    
    private var listenFD: Int32 = -1
    private var continuation: AsyncStream<Connection>.Continuation?
    
    // MARK: - Initializer
    init(path: String) {
        self.path = path
    }
    
    // MARK: - Public
    nonisolated static func isLive(path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        
        guard fd >= 0 else { return false }
        
        defer { close(fd) }
        
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        
        let bytes = Array(path.utf8)
        
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
        
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: bytes.count + 1) { characters in
                for (index, byte) in bytes.enumerated() {
                    characters[index] = CChar(bitPattern: byte)
                }
                
                characters[bytes.count] = 0
            }
        }
        
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                connect(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        
        return result == 0
    }
    
    func start() throws -> AsyncStream<Connection> {
        try? FileManager.default.removeItem(atPath: path)
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: path).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        
        guard fd >= 0 else {
            throw SocketError("socket() failed: errno=\(errno)")
        }
        
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        
        let pathBytes = Array(path.utf8)
        
        guard pathBytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            close(fd)
            
            throw SocketError("socket path too long: \(path)")
        }
        
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(
                to: CChar.self,
                capacity: pathBytes.count + 1
            ) { characters in
                for (index, byte) in pathBytes.enumerated() {
                    characters[index] = CChar(bitPattern: byte)
                }
                
                characters[pathBytes.count] = 0
            }
        }
        
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                bind(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        
        guard bindResult == 0 else {
            let bindErrno = errno
            close(fd)
            
            throw SocketError("bind() failed: errno=\(bindErrno)")
        }
        
        guard listen(fd, 32) == 0 else {
            let listenErrno = errno
            close(fd)
            
            throw SocketError("listen() failed: errno=\(listenErrno)")
        }
        
        self.listenFD = fd
        
        let stream = AsyncStream<Connection> { continuation in
            self.continuation = continuation
            continuation.onTermination = { @Sendable _ in
                Task { await self.stop() }
            }
        }
        let capturedFD = fd
        let publish: @Sendable (Connection) -> Void = { [weak self] connection in
            Task { await self?.publish(connection) }
        }
        
        // `accept` blocks for as long as nobody connects, so it gets a thread
        // of its own. Closing the listening descriptor ends it.
        let thread = Thread {
            var consecutiveFailures = 0
            
            while true {
                var clientAddress = sockaddr_un()
                var length: socklen_t = socklen_t(MemoryLayout<sockaddr_un>.size)
                let clientFD = withUnsafeMutablePointer(to: &clientAddress) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                        accept(capturedFD, socketAddress, &length)
                    }
                }
                
                if clientFD < 0 {
                    if errno == EBADF || errno == EINVAL { break }
                    // A client that left before its connection was taken is
                    // nothing the listener failed at.
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    
                    let acceptErrno = errno
                    consecutiveFailures += 1
                    
                    let backoffMs = min(100 << min(consecutiveFailures - 1, 6), 5_000)
                    
                    FileHandle.standardError.write(Data(
                        "forge: accept failed (errno \(acceptErrno), consecutive \(consecutiveFailures)), retrying in \(backoffMs)ms\n".utf8
                    ))
                    
                    Thread.sleep(forTimeInterval: Double(backoffMs) / 1_000)
                    
                    continue
                }
                
                consecutiveFailures = 0
                
                var one: Int32 = 1
                _ = setsockopt(
                    clientFD,
                    SOL_SOCKET,
                    SO_NOSIGPIPE,
                    &one,
                    socklen_t(MemoryLayout<Int32>.size)
                )
                
                publish(Connection(fd: clientFD))
            }
        }
        thread.name = "forge.socket.accept"
        thread.start()
        
        return stream
    }
    
    func stop() {
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
        
        continuation?.finish()
        continuation = nil
        
        try? FileManager.default.removeItem(atPath: path)
    }
    
    // MARK: - Private
    private func publish(_ connection: Connection) {
        continuation?.yield(connection)
    }
}
