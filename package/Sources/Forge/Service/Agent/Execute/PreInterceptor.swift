//
//  PreInterceptor.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

protocol PreInterceptor: Sendable {
    var name: String { get }

    func before(_ invocation: AgentInvocation) async throws -> AgentInvocation
}
