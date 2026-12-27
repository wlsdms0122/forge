//
//  ConnectionCloseTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Darwin
@testable import Forge
import Foundation
import Testing

@Suite("ConnectionClose Tests")
struct ConnectionCloseTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a send after close does not write to a reused fd")
    func sendAfterCloseDoesNotWriteToReusedFD() async throws {
        // Tests run in parallel and open fds of their own, so the closed
        // number is not always free to reuse. Each attempt that finds it
        // taken is set up again; one that takes it decides.
        for _ in 0..<20 {
            // Given
            var fds: [Int32] = [0, 0]
            #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
            let (ours, peer) = (fds[0], fds[1])
            // The pipe is opened before the close, so it cannot take the
            // closed number itself.
            var pipeFDs: [Int32] = [0, 0]
            #expect(pipe(&pipeFDs) == 0)
            let connection = Connection(fd: ours)
            let drain = Task { for await _ in await connection.frames() {} }
            Darwin.close(peer)
            _ = await drain.value
            await connection.close()
            let deadline = ContinuousClock.now + .seconds(1)
            while fcntl(ours, F_GETFD) != -1, ContinuousClock.now < deadline {
                await Task.yield()
            }
            // F_DUPFD takes the number only while it is free, where dup2
            // would replace another test's fd.
            let reused = fcntl(pipeFDs[1], F_DUPFD, ours)
            defer {
                Darwin.close(pipeFDs[0])
                Darwin.close(pipeFDs[1])
                Darwin.close(reused)
            }
            guard reused == ours else { continue }
            
            // When
            await connection.send(Data("late-write-must-not-appear\n".utf8))
            
            // Then
            let flags = fcntl(pipeFDs[0], F_GETFL)
            _ = fcntl(pipeFDs[0], F_SETFL, flags | O_NONBLOCK)
            var buffer = [UInt8](repeating: 0, count: 128)
            let bytesRead = read(pipeFDs[0], &buffer, buffer.count)
            #expect(bytesRead <= 0, "a late send on a closed connection leaked into a reused fd: \(String(decoding: buffer.prefix(max(bytesRead, 0)), as: UTF8.self))")
            
            return
        }
        
        Issue.record("the closed fd number was taken in every attempt; the reuse was never set up")
    }
    
    @Test("writes made before close are flushed before closing")
    func writesBeforeCloseAreFlushed() async throws {
        // Given
        var fds: [Int32] = [0, 0]
        #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
        let (ours, peer) = (fds[0], fds[1])
        defer { Darwin.close(peer) }
        let connection = Connection(fd: ours)
        
        // When
        await connection.send(Data("hello\n".utf8))
        await connection.close()
        
        // Then
        var buffer = [UInt8](repeating: 0, count: 64)
        let bytesRead = read(peer, &buffer, buffer.count)
        #expect(String(decoding: buffer.prefix(max(bytesRead, 0)), as: UTF8.self) == "hello\n")
    }
    
    @Test("a disconnect ends a write that waits for a peer that does not read")
    func disconnectEndsABlockedWrite() async throws {
        // Given
        var fds: [Int32] = [0, 0]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
        let (ours, peer) = (fds[0], fds[1])
        var on: Int32 = 1
        setsockopt(ours, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let connection = Connection(fd: ours)
        let size = 4 * 1_024 * 1_024
        let sending = Task { await connection.send(Data(repeating: 0x78, count: size)) }
        // Once its first byte has come, the write is under way and larger than the socket holds.
        var byte: UInt8 = 0
        
        while recv(peer, &byte, 1, MSG_PEEK | MSG_DONTWAIT) != 1 { try await Task.sleep(for: .milliseconds(10)) }
        
        // When
        await connection.disconnect()
        
        // Then
        await sending.value
        
        let left = try FileHandle(fileDescriptor: peer, closeOnDealloc: true).readToEnd() ?? Data()
        #expect(left.count < size)
    }
    
    // MARK: - Public
    // MARK: - Private
}
