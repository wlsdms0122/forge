//
//  ServiceMessenger+Testing.swift
//  ForgeTests
//
//  Created by JSilver on 12/30/26.
//

@testable import Forge
import Foundation

extension ServiceMessenger {
    /// One of a daemon whose configuration gives no service.
    init(serviceBus: ServiceBus, workRegistry: WorkRegistry) {
        self.init(
            serviceBus: serviceBus,
            supervisor: ServiceSupervisor(
                services: [],
                directory: FileManager.default.temporaryDirectory,
                tokenAuthority: TokenAuthority(),
                lastRegistered: { _ in nil }
            ),
            workRegistry: workRegistry
        )
    }
}
