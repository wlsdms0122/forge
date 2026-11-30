//
//  Connection.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Darwin

actor Connection {
    // MARK: - Property
    let id: UUID = UUID()
    
    private let fd: Int32
    private let readQueue = DispatchQueue(label: "forge.conn.read")
    private let writeQueue = DispatchQueue(label: "forge.conn.write")
    
    private var lineBuffer = LineBuffer()
    private var continuation: AsyncStream<Data>.Continuation?
    private var source: (any DispatchSourceRead)?
    private var closed = false
    
    // MARK: - Initializer
    init(fd: Int32) {
        self.fd = fd
    }
    
    // MARK: - Public
    func frames() -> AsyncStream<Data> {
        let stream = AsyncStream<Data> { continuation in
            self.continuation = continuation
        }
        
        if closed {
            continuation?.finish()
            continuation = nil
        } else if source == nil {
            spawnReadLoop()
        }
        
        return stream
    }
    
    func send(_ data: Data) async {
        guard !closed else { return }
        
        let capturedFD = fd
        
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writeQueue.async {
                _ = data.withUnsafeBytes { buffer -> Int in
                    var written = 0
                    
                    while written < buffer.count {
                        let count = write(
                            capturedFD,
                            buffer.baseAddress!.advanced(by: written),
                            buffer.count - written
                        )
                        
                        if count <= 0 { break }
                        
                        written += count
                    }
                    
                    return written
                }
                
                continuation.resume()
            }
        }
    }
    
    func close() {
        guard !closed else { return }
        
        closed = true
        
        continuation?.finish()
        continuation = nil
        
        // A source that reads the descriptor has to be done with it first:
        // its cancellation ends the read loop, which closes the descriptor.
        if let source {
            source.cancel()
        } else {
            closeDescriptor()
        }
    }
    
    // MARK: - Private
    private func spawnReadLoop() {
        let descriptor = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: readQueue)
        let (chunks, chunkContinuation) = AsyncStream<Data>.makeStream()
        
        // The descriptor stays blocking for the write queue, so each read asks
        // not to wait on its own.
        source.setEventHandler { [weak source] in
            var buffer = [UInt8](repeating: 0, count: 64 * 1024)
            let count = recv(descriptor, &buffer, buffer.count, MSG_DONTWAIT)
            
            if count > 0 {
                chunkContinuation.yield(Data(buffer[0..<count]))
            } else if count == 0 || (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR) {
                source?.cancel()
            }
        }
        source.setCancelHandler { chunkContinuation.finish() }
        source.resume()
        
        self.source = source
        
        Task {
            for await chunk in chunks { absorb(chunk) }
            
            finish()
        }
    }
    
    private func absorb(_ data: Data) {
        for frame in lineBuffer.append(data) {
            continuation?.yield(frame)
        }
    }
    
    // Runs once the source is cancelled and its handlers have returned.
    private func finish() {
        closed = true
        
        continuation?.finish()
        continuation = nil
        source = nil
        
        closeDescriptor()
    }
    
    // Queued behind the writes already accepted, so they reach the peer first.
    private func closeDescriptor() {
        let descriptor = fd
        
        writeQueue.async { _ = Darwin.close(descriptor) }
    }
}
