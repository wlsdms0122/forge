//
//  Message.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

/// What one `service.send` brought: who sent it, from forge's envelope, and the payload.
struct Message<Request> {
    // MARK: - Property
    let sender: Sender
    let request: Request
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
