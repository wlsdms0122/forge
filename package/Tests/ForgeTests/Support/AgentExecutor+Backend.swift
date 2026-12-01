//
//  AgentExecutor+Backend.swift
//  ForgeTests
//
//  Created by JSilver on 10/24/26.
//

@testable import Forge

extension AgentExecutor {
    // An executor with one backend, registered under the provider `claude`.
    init(
        backend: any Backend,
        preInterceptors: [any PreInterceptor] = [],
        postInterceptors: [any PostInterceptor] = [],
        errorInterceptors: [any ErrorInterceptor] = []
    ) {
        self.init(
            backends: BackendRegistry(["claude": backend]),
            preInterceptors: preInterceptors,
            postInterceptors: postInterceptors,
            errorInterceptors: errorInterceptors
        )
    }
}
