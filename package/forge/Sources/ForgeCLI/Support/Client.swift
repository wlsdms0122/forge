//
//  Client.swift
//  ForgeCLI
//
//  Created by JSilver on 8/11/26.
//

import Forge
import Foundation

/// The daemon as a command sees it: a socket, the token to speak with, and the
/// command path to name when something goes wrong. A client command is one RPC
/// and then exit, so every failure on that path is terminal: `call` answers a
/// result or does not return.
struct Client {
    // MARK: - Property
    // Read directly by the commands that open their own connection.
    let socketPath: String
    let token: String
    
    private let context: String
    
    // MARK: - Initializer
    init(_ global: GlobalOptions, context: String) {
        self.init(global, context: context, token: Client.resolvedToken(from: global.token))
    }
    
    /// `daemon.status` is the one method the daemon answers unauthenticated, so
    /// its caller passes whatever token it happens to have instead of demanding
    /// one up front.
    init(_ global: GlobalOptions, context: String, token: String) {
        do {
            self.socketPath = try Instance.clientSocket(instance: global.instance)
        } catch {
            die("\(error)", code: 4)
        }
        
        self.token = token
        self.context = context
    }
    
    // MARK: - Public
    func call(_ method: String, _ parameters: [String: JSONValue] = [:]) -> JSONValue {
        switch send(method, parameters) {
        case let .ok(result):
            return result
        
        case let .err(type, message):
            fail(type: type, message: message)
        }
    }
    
    /// For the caller that reads the failure before giving up: `forge status`
    /// turns a dead socket into a diagnosis rather than an error line.
    func send(_ method: String, _ parameters: [String: JSONValue] = [:]) -> RPCResult {
        var parameters = parameters
        parameters["token"] = .string(token)
        
        return RPC.call(socketPath: socketPath, method: method, params: parameters)
    }
    
    /// Opens the stream of a method and answers with its connection and its
    /// first line, the acknowledgement, as the daemon wrote it.
    func open(
        _ method: String,
        _ parameters: [String: JSONValue]
    ) -> (socket: StreamSocket, acknowledgement: Data) {
        var parameters = parameters
        parameters["token"] = .string(token)
        
        guard let request = RPC.requestLine(method: method, params: parameters) else {
            die("\(context): encode request failed", code: 4)
        }
        
        guard let socket = StreamSocket(path: socketPath) else {
            die("\(context): connect failed (socket=\(socketPath))", code: 5)
        }
        
        guard socket.writeLine(request) else {
            die("\(context): write failed", code: 5)
        }
        
        guard let acknowledgement = socket.readFrame() else {
            die("\(context): no ack from daemon", code: 5)
        }
        
        if case let .err(type, message) = RPC.parseFrame(acknowledgement) {
            fail(type: type, message: message)
        }
        
        return (socket, acknowledgement)
    }
    
    func fail(type: String, message: String) -> Never {
        // `ClientError` is this program's own, and no type a method answers.
        let refusal = type == "ClientError" ? message : "\(type): \(message)"
        
        die("\(context): \(refusal)", code: type == "TokenRejected" ? 6 : 5)
    }
    
    // MARK: - Private
    private static func resolvedToken(from flag: String?) -> String {
        if let flag, !flag.isEmpty { return flag }
        
        if
            let fromEnvironment = ProcessInfo.processInfo.environment["FORGE_ACCESS_TOKEN"],
            !fromEnvironment.isEmpty
        {
            return fromEnvironment
        }
        
        die(
            "no token: pass --token or set FORGE_ACCESS_TOKEN"
                + " (issue one with `forge token issue <principal>`)",
            code: 4
        )
    }
}
