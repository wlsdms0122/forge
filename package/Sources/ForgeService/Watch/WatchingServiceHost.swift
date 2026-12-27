//
//  WatchingServiceHost.swift
//  ForgeService
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// Runs a service as `ServiceHost` does, and tells it which runs are over.
///
/// Forge counts a run among the ended before it answers whoever waited for it.
/// So a watch that is begun once a request has come shows the end of every run
/// the caller has seen end, and the service is told of it before it answers.
public struct WatchingServiceHost<Hosted: RunWatching> {
    // MARK: - Property
    private var host: ServiceHost<Hosted>
    private let beginWatch: () throws -> RunWatch?
    private var watch: RunWatch?
    
    // MARK: - Initializer
    public init(_ service: Hosted) {
        self.init(service) { try RunWatch() }
    }
    
    init(_ service: Hosted, beginWatch: @escaping () throws -> RunWatch?) {
        self.host = ServiceHost(service)
        self.beginWatch = beginWatch
    }
    
    // MARK: - Public
    /// Runs until forge leaves or the service throws, as `ServiceHost` does.
    public mutating func run() throws -> Never {
        let registration = try ForgeRegistration(service: Hosted.name, schema: Hosted.schema)
        
        try settle()
        
        while true {
            for answer in try take(registration.lines.takeLines()) { try registration.write(line: answer) }
            
            let ready = try readable(registration.lines, watch?.lines)
            
            // Before forge is found to have left, so that the ends it told of
            // while it stopped are kept.
            if ready.contains(1) { try follow() }
            if ready.contains(0), !registration.lines.receive() { throw ForgeLeft(service: Hosted.name) }
        }
    }
    
    /// The lines have all come in, so requests that follow each other are
    /// answered from one watch. One between them may name a run to the service
    /// that has ended since, and the next is answered from another.
    mutating func take(_ lines: [Data]) throws -> [Data] {
        var isSettled = false
        var answers: [Data] = []
        
        for frame in try lines.map(host.frame(from:)) {
            let tellsOfRuns = tellsOfRuns(frame)
            
            if tellsOfRuns, !isSettled { try settle() }
            
            isSettled = tellsOfRuns
            answers += try host.answers(to: frame)
        }
        
        return answers
    }
    
    // MARK: - Private
    private func tellsOfRuns(_ frame: Frame<Hosted.Request>) -> Bool {
        guard case let .message(_, .success(message)) = frame else { return false }
        
        return host.service.tellsOfRuns(message.request, to: message.sender)
    }
    
    /// Begins the watch anew and tells the service what it shows.
    private mutating func settle() throws {
        guard let watch = try autoreleasepool(invoking: beginWatch) else { throw ForgeLeft(service: Hosted.name) }
        
        self.watch = watch
        try host.service.settle(watch.runs)
    }
    
    /// Tells the service of the ends that came in. A watch ends where forge has
    /// forgotten an end it had not told, and the next one shows how things stand.
    private mutating func follow() throws {
        guard let watch else { return }
        
        let goesOn = watch.lines.receive()
        
        for run in try watch.takeEnds() { try host.service.end(run) }
        
        if !goesOn { try settle() }
    }
    
    /// Waits until one of the readers has something or has ended, and says which.
    private func readable(_ readers: LineReader?...) throws -> Set<Int> {
        var descriptors = readers.map { reader in
            pollfd(fd: reader?.fileDescriptor ?? -1, events: Int16(POLLIN), revents: 0)
        }
        
        while poll(&descriptors, nfds_t(descriptors.count), -1) < 0 {
            guard errno == EINTR else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        
        return Set(descriptors.indices.filter { index in descriptors[index].revents != 0 })
    }
}
