//
//  SessionHoldConnection.swift
//  ForgeCLI
//
//  Created by JSilver on 12/9/26.
//

import Foundation
import Forge

// A connection that holds a session's name in the daemon for as long as it
// stays open. The daemon lets the name go when the connection closes, which
// this process ending does too.
final class SessionHoldConnection: @unchecked Sendable {
    // MARK: - Property
    private let socketPath: String
    private let params: [String: JSONValue]
    
    private var socket: StreamSocket?
    
    // MARK: - Initializer
    init(_ client: Client, name: String, command: [String]) {
        self.socketPath = client.socketPath
        
        var params: [String: JSONValue] = [
            "name": .string(name),
            "pid": .int(Int(getpid())),
            "command": .string(command.joined(separator: " "))
        ]
        params["token"] = client.token.map { token in .string(token) }
        
        self.params = params
    }
    
    // MARK: - Public
    // Returns once the daemon holds the name for this process, or why it does not.
    func take() -> RPCResult {
        guard let request = RPC.requestLine(method: "session.hold", params: params) else {
            return .err(type: "ClientError", message: "encode request failed")
        }
        guard let socket = StreamSocket(path: socketPath) else {
            return .err(type: "ClientError", message: "connect failed (socket=\(socketPath))")
        }
        guard socket.writeLine(request) else {
            socket.close()
            
            return .err(type: "ClientError", message: "write failed")
        }
        guard let frame = socket.readFrame() else {
            socket.close()
            
            return .err(type: "ClientError", message: "connection closed before the session was held")
        }
        
        let result = RPC.parseFrame(frame)
        
        if case .ok = result {
            self.socket = socket
        } else {
            socket.close()
        }
        
        return result
    }
    
    // Returns when the connection ends while this process runs: the daemon
    // went away, and the hold with it.
    func wait() {
        while socket?.readFrame() != nil {}
    }

    // Calls back once when `wait` would return, without blocking the caller.
    func watch(onLost: @escaping @Sendable () -> Void) {
        let thread = Thread { [self] in
            wait()
            onLost()
        }

        thread.start()
    }
    
    // MARK: - Private
}
