//
//  ServiceRegisterMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ServiceRegisterMethod: Sendable {
    // MARK: - Property
    let serviceBus: ServiceBus

    // MARK: - Initializer
    init(serviceBus: ServiceBus) {
        self.serviceBus = serviceBus
    }

    // MARK: - Public
    func handle(
        _ request: RPCRequest,
        claims: TokenClaims,
        sink: any EventSink
    ) async throws {
        guard let service = request.params["service"]?.stringValue, !service.isEmpty else {
            throw ProtocolError("service.register: 'service' (string) required")
        }

        try ServiceAuthorization.requireActingAs(
            service,
            claims: claims,
            method: "service.register"
        )

        let schema = request.params["schema"]?.objectValue.map(JSONValue.object)

        // A message may be sent to the name as soon as it is up, and the
        // acknowledgement is the connection's first line.
        await sink.emit([
            "id":     .string(request.id),
            "result": ["registered": true, "service": .string(service)]
        ])

        let handle = await serviceBus.register(service: service, schema: schema, sink: sink)

        // The connection closing cancels this task.
        do {
            try await Task.sleep(for: .seconds(1_000_000_000))
        } catch {
        }

        await serviceBus.unregister(service: service, handle: handle)
    }

    // MARK: - Private
}
