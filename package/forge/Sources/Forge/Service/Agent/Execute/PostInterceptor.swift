//
//  PostInterceptor.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

protocol PostInterceptor: Sendable {
    var name: String { get }

    func after(_ invocation: AgentInvocation, _ response: BackendResponse) async
}
