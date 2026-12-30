//
//  ServiceRegisterMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ServiceRegisterMethod Tests")
struct ServiceRegisterMethodTests {
    /// Has the service sent to, if its name is up, while the acknowledgement
    /// is still being written.
    private actor EagerSenderSink: EventSink {
        // MARK: - Property
        private(set) var frames: [JSONValue] = []
        
        private let bus: ServiceBus
        
        // MARK: - Initializer
        init(bus: ServiceBus) {
            self.bus = bus
        }
        
        // MARK: - Public
        func emit(_ frame: JSONValue) async {
            if frame["result"] != nil, let handle = await bus.handle(service: "svc") {
                Task {
                    try await handle.send(
                        envelope: MessageEnvelope(runID: "w", origin: .rpc, rootID: nil, nodeID: nil, correlator: nil),
                        payload: [:],
                        isAsync: true
                    )
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            
            frames.append(frame)
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private let temporary = TemporaryDirectory("register")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("The acknowledgement is the first line, whatever is sent to the name meanwhile")
    func acknowledgementComesFirst() async throws {
        // Given
        let bus = ServiceBus()
        let sut = ServiceRegisterMethod(serviceBus: bus)
        let sink = EagerSenderSink(bus: bus)
        
        // When
        let registration = Task {
            try await sut.handle(
                RPCRequest(id: "r", method: "service.register", params: ["service": "svc"]),
                claims: TokenClaims(principal: "service:svc"),
                sink: sink
            )
        }
        while await bus.handle(service: "svc") == nil { try await Task.sleep(for: .milliseconds(5)) }
        while await sink.frames.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        registration.cancel()
        
        // Then
        #expect(await sink.frames.first?["id"]?.stringValue == "r")
        #expect(await sink.frames.last?["kind"]?.stringValue == "service.message")
    }
    
    @Test("A registration that takes a name ends the connection that held it")
    func takingANameEndsTheConnectionThatHeldIt() async throws {
        // Given
        let authority = TokenAuthority()
        let router = try makeRouter(authority)
        let register = #"{"id":"r","method":"service.register","params":{"service":"svc","token":"\#(authority.mint(TokenClaims(principal: "system:admin")))"}}"#
        let first = ServedConnection(router: router)
        let second = ServedConnection(router: router)
        first.send(register)
        guard case .line = try await first.read() else {
            Issue.record("the first registration was not acknowledged")
            
            return
        }
        
        // When
        second.send(register)
        
        // Then
        guard case .line = try await second.read() else {
            Issue.record("the second registration was not acknowledged")
            
            return
        }
        #expect(try await first.read() == .ended)
        #expect(try await second.read(within: .milliseconds(200)) == .nothing)
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeRouter(_ authority: TokenAuthority) throws -> RPCRouter {
        let home = try temporary.make()
        let bus = ServiceBus()
        let service = ServiceNamespace(
            supervisor: ServiceSupervisor(services: [], directory: home, tokenAuthority: authority, lastRegistered: { _ in nil }),
            serviceBus: bus,
            messenger: ServiceMessenger(serviceBus: bus, workRegistry: WorkRegistry())
        )
        
        return RPCRouter(methods: service.methods, authority: authority)
    }
}
