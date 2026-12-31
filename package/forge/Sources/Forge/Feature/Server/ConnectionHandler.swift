//
//  ConnectionHandler.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

actor ConnectionHandler {
    // MARK: - Property
    private let connection: Connection
    private let router: RPCRouter
    
    private var inFlightTasks: [Int: Task<Void, Never>] = [:]
    private var nextTaskID: Int = 0
    
    // MARK: - Initializer
    init(connection: Connection, router: RPCRouter) {
        self.connection = connection
        self.router = router
    }
    
    // MARK: - Public
    func run() async {
        let sink = ConnectionSink(connection: connection)
        let isOwner = connection.peerUser == geteuid()
        
        for await frame in await connection.frames() {
            let id = nextTaskID
            nextTaskID &+= 1
            
            let task = Task { [connection, router, sink] in
                await Self.handleOne(
                    frame: frame,
                    connection: connection,
                    isOwner: isOwner,
                    router: router,
                    sink: sink
                )
                
                self.inFlightTasks.removeValue(forKey: id)
            }
            
            inFlightTasks[id] = task
        }
        
        let tasks = Array(inFlightTasks.values)
        
        // A peer that only ended its own side still reads its answers.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [connection] in
                await connection.departure()
                
                for task in tasks { task.cancel() }
            }
            
            for task in tasks { await task.value }
            
            group.cancelAll()
        }
        
        await connection.close()
        
        inFlightTasks.removeAll()
    }
    
    // MARK: - Private
    private static func handleOne(
        frame: Data,
        connection: Connection,
        isOwner: Bool,
        router: RPCRouter,
        sink: ConnectionSink
    ) async {
        let request: RPCRequest
        
        do {
            request = try RPCRequest.decode(frame)
        } catch {
            await Log.shared.append(
                "rpc.malformed",
                [
                    "line_preview": String(decoding: frame.prefix(200), as: UTF8.self),
                    "error": String(describing: error)
                ],
                level: .error,
                category: "runtime.rpc"
            )

            let response = RPCResponse(id: RPCRequest.id(in: frame), error: error)

            if let data = try? response.encode() { await connection.send(data) }

            return
        }
        
        if let streamingHandler = router.streamingHandler(for: request.method, isOwner: isOwner) {
            do {
                try await streamingHandler(request, sink)
            } catch is CancellationError {
            } catch {
                let response = RPCResponse(id: request.id, error: error)
                
                if let data = try? response.encode() { await connection.send(data) }
            }
            
            return
        }
        
        let response: RPCResponse
        
        do {
            let result = try await router.dispatch(request, isOwner: isOwner)
            response = RPCResponse(id: request.id, result: result)
        } catch {
            response = RPCResponse(id: request.id, error: error)
        }
        
        if let data = try? response.encode() {
            await connection.send(data)
        }
    }
}
