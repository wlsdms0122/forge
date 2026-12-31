//
//  UnixSocketServerTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
import Darwin
@testable import Forge

@Suite("UnixSocketServer Tests")
struct UnixSocketServerTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("with no socket file, answers not live")
    func isLiveFalseForAbsentSocket() {
        // Given
        let path = "/tmp/forge-absent-\(UUID().uuidString.prefix(8)).sock"

        // Then
        #expect(!UnixSocketServer.isLive(path: path), "a path nobody listens on is not live")
    }
    
    @Test("a leftover stale socket file is not reported as live")
    func isLiveFalseForStaleSocketFile() throws {
        // Given
        let path = "/tmp/forge-stale-\(UUID().uuidString.prefix(8)).sock"
        FileManager.default.createFile(atPath: path, contents: Data())
        defer { try? FileManager.default.removeItem(atPath: path) }

        // Then
        #expect(!UnixSocketServer.isLive(path: path), "socket connect fails on a regular file")
    }
    
    @Test("connections held open do not keep a new one from being answered")
    func heldConnectionsDoNotStarveNewOne() async throws {
        // Given
        let path = "/tmp/forge-held-\(UUID().uuidString.prefix(8)).sock"
        let sut = UnixSocketServer(path: path)
        let connections = try await sut.start()
        let echo = Task {
            for await connection in connections {
                Task {
                    for await frame in await connection.frames() {
                        await connection.send(frame + Data([0x0a]))
                    }
                }
            }
        }
        let held = try (0..<200).map { _ in
            try connect(to: path)
        }
        
        // When
        let client = try connect(to: path)
        let reply = await exchange("ping\n", over: client)
        
        // Then
        #expect(reply == "ping\n")
        
        for descriptor in held + [client] { Darwin.close(descriptor) }
        
        echo.cancel()
        await sut.stop()
    }
    
    @Test("a connection tells the user its peer runs as")
    func connectionTellsItsPeersUser() async throws {
        // Given
        let path = "/tmp/forge-peer-\(UUID().uuidString.prefix(8)).sock"
        let sut = UnixSocketServer(path: path)
        var connections = try await sut.start().makeAsyncIterator()
        
        // When
        let client = try connect(to: path)
        let user = await connections.next()?.peerUser
        
        // Then
        #expect(user == geteuid())
        
        Darwin.close(client)
        await sut.stop()
    }
    
    // MARK: - Private
    private func connect(to path: String) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: path.utf8.count + 1) { characters in
                _ = strlcpy(characters, path, path.utf8.count + 1)
            }
        }
        
        // A full backlog refuses a connection the listener has not taken yet.
        for _ in 0..<200 {
            let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
            let result = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    Darwin.connect(descriptor, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            
            if result == 0 { return descriptor }
            
            Darwin.close(descriptor)
            usleep(10_000)
        }
        
        throw SocketError("connect() failed: errno=\(errno)")
    }
    
    // Runs off the cooperative pool, so the blocking read waits on the server alone.
    private func exchange(_ line: String, over descriptor: Int32) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                var timeout = timeval(tv_sec: 10, tv_usec: 0)
                _ = setsockopt(
                    descriptor,
                    SOL_SOCKET,
                    SO_RCVTIMEO,
                    &timeout,
                    socklen_t(MemoryLayout<timeval>.size)
                )
                _ = line.withCString { write(descriptor, $0, strlen($0)) }
                
                var buffer = [UInt8](repeating: 0, count: 64)
                let count = read(descriptor, &buffer, buffer.count)
                
                continuation.resume(returning: String(decoding: buffer.prefix(max(count, 0)), as: UTF8.self))
            }
        }
    }
}
