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
        let service = try request.fields.requiredText("service")

        try ServiceAuthorization.requireActingAs(
            service,
            claims: claims,
            method: "service.register"
        )

        let schema = try request.fields.object("schema").map(JSONValue.object)

        let handle = await serviceBus.register(
            service: service,
            schema: schema,
            sink: sink,
            acknowledgement: [
                "id": .string(request.id),
                "result": ["registered": true, "service": .string(service)]
            ]
        )

        // The connection closing cancels this task.
        do {
            try await Task.sleep(for: .seconds(1_000_000_000))
        } catch {
        }

        await serviceBus.unregister(service: service, handle: handle)
    }

    // MARK: - Private
}
