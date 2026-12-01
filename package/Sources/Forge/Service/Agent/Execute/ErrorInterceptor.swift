//
//  ErrorInterceptor.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

protocol ErrorInterceptor: Sendable {
    var name: String { get }

    func onError(_ invocation: AgentInvocation, _ error: any Error) async -> ErrorAction
}
