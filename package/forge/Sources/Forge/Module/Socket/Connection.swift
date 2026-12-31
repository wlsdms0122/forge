//
//  Connection.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Darwin
import Foundation

actor Connection {
    // MARK: - Property
    let id: UUID = UUID()
    /// The user the peer ran as when it connected, as the kernel tells it, or
    /// nil where it does not.
    let peerUser: uid_t?
    
    private let fd: Int32
    private let readQueue = DispatchQueue(label: "forge.conn.read")
    private let writeQueue = DispatchQueue(label: "forge.conn.write")
    
    private var lineBuffer = LineBuffer()
    private var continuation: AsyncStream<Data>.Continuation?
    private var source: (any DispatchSourceRead)?
    private var departing: (any DispatchSourceRead)?
    private var closed = false
    
    // MARK: - Initializer
    init(fd: Int32) {
        var user: uid_t = 0
        var group: gid_t = 0
        
        self.fd = fd
        self.peerUser = getpeereid(fd, &user, &group) == 0 ? user : nil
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
                    guard let start = buffer.baseAddress else { return 0 }
                    
                    var written = 0
                    
                    while written < buffer.count {
                        let count = write(
                            capturedFD,
                            start.advanced(by: written),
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
        departing?.cancel()
        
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
    
    /// Closes the connection of a peer that does not read. `close` waits for
    /// the writes before it, and one of those may wait for the peer.
    func disconnect() {
        guard !closed else { return }
        
        shutdown(fd, SHUT_RDWR)
        close()
    }
    
    /// Returns once the peer can read no more, or the connection is closed. The
    /// end of what the peer writes does not say so: it may have ended its own
    /// side alone.
    func departure() async {
        guard !closed else { return }
        
        let queue = kqueue()
        var change = kevent(
            ident: UInt(fd),
            filter: Int16(EVFILT_WRITE),
            flags: UInt16(EV_ADD | EV_CLEAR),
            fflags: 0,
            data: 0,
            udata: nil
        )
        kevent(queue, &change, 1, nil, 0, nil)
        
        let (departures, departed) = AsyncStream<Void>.makeStream()
        let source = DispatchSource.makeReadSource(fileDescriptor: queue, queue: readQueue)
        
        source.setEventHandler { [weak source] in
            var event = kevent()
            var now = timespec()
            
            guard kevent(queue, nil, 0, &event, 1, &now) > 0, event.flags & UInt16(EV_EOF) != 0 else { return }
            
            source?.cancel()
        }
        source.setCancelHandler {
            _ = Darwin.close(queue)
            departed.finish()
        }
        source.resume()
        departing = source
        
        for await _ in departures { }
        
        source.cancel()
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
    
    /// Runs once the source is cancelled and its handlers have returned. A peer
    /// that ended its own side alone may still read, so the descriptor stays
    /// until `close`.
    private func finish() {
        continuation?.finish()
        continuation = nil
        source = nil
        
        if closed { closeDescriptor() }
    }
    
    /// Queued behind the writes already accepted, so they reach the peer first.
    private func closeDescriptor() {
        let descriptor = fd
        
        writeQueue.async { _ = Darwin.close(descriptor) }
    }
}
