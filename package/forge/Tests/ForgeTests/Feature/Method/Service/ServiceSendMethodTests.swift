//
//  ServiceSendMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ServiceSendMethod Tests")
struct ServiceSendMethodTests {
    // MARK: - Property
    private let bus = ServiceBus()
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a send to a name no service is registered under fails with ServiceUnavailable", arguments: [false, true])
    func unregisteredServiceIsUnavailable(isAsync: Bool) async throws {
        // Given
        let sut = method()
        
        // When
        let error = await #expect(throws: ServiceUnavailable.self) {
            try await sut.handle(Self.request(isAsync: isAsync), claims: Self.claims)
        }
        
        // Then
        #expect(ErrorObject(try #require(error)).type == "ServiceUnavailable")
        #expect(error?.message.contains("'svc'") == true)
    }
    
    @Test("a service on its way is waited for as long as the messenger has patience", arguments: [false, true])
    func patienceEnds(isAsync: Bool) async throws {
        // Given
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("forge-send-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let supervisor = ServiceSupervisor(
            services: [ServiceConfig(name: "svc", command: ["/bin/sleep", "60"], autoSpawn: false, spawnOnSend: true)],
            directory: directory,
            tokenAuthority: TokenAuthority(),
            lastRegistered: { _ in nil }
        )
        await supervisor.boot()
        let sut = ServiceSendMethod(
            messenger: ServiceMessenger(
                serviceBus: bus,
                supervisor: supervisor,
                workRegistry: WorkRegistry(),
                patience: .milliseconds(200)
            )
        )
        
        // When
        let error = await #expect(throws: ServiceUnavailable.self) {
            try await sut.handle(Self.request(isAsync: isAsync), claims: Self.claims)
        }
        
        // Then
        #expect(error?.message.contains("did not register") == true)
        #expect(await supervisor.statuses().map(\.state) == ["running"])
        await supervisor.stopAll()
    }
    
    @Test("a send the service answers with an error fails with ServiceFailed and the service's message")
    func errorAnswerIsServiceFailed() async throws {
        // Given
        let sut = method()
        let service = StubService()
        _ = await bus.register(service: "svc", schema: nil, sink: service)
        let sent = Task { try await sut.handle(Self.request(), claims: Self.claims) }
        
        // When
        await bus.deliverError(service: "svc", messageID: try await service.messageID(), message: "no such room")
        
        // Then
        let error = await #expect(throws: ServiceFailed.self) { try await sent.value }
        #expect(error?.message == "no such room")
    }
    
    @Test("the envelope names an operator by its principal")
    func envelopeNamesTheOperator() async throws {
        // Given
        let sut = method()
        let service = StubService()
        _ = await bus.register(service: "svc", schema: nil, sink: service)
        
        // When
        _ = try await sut.handle(
            Self.request(isAsync: true),
            claims: TokenClaims(principal: "admin:jineun")
        )
        
        // Then
        #expect(try await service.frame(0)["envelope"] == [
            "run_id": "",
            "origin": DispatchOrigin.rpc.jsonValue,
            "principal": "admin:jineun"
        ])
    }
    
    // MARK: - Public
    // MARK: - Private
    private static let claims = TokenClaims(principal: "system:admin")
    
    private static func request(isAsync: Bool = false) -> RPCRequest {
        RPCRequest(
            id: "1",
            method: "service.send",
            params: ["service": "svc", "payload": ["text": "hi"], "async": .bool(isAsync)]
        )
    }
    
    private func method() -> ServiceSendMethod {
        ServiceSendMethod(messenger: ServiceMessenger(serviceBus: bus, workRegistry: WorkRegistry()))
    }
}
