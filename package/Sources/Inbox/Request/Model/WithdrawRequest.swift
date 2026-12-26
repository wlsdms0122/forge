//
//  WithdrawRequest.swift
//  Inbox
//
//  Created by JSilver on 12/27/26.
//

public struct WithdrawRequest: Equatable, Sendable {
    // MARK: - Property
    public let id: String
    
    // MARK: - Initializer
    public init(id: String) {
        self.id = id
    }
    
    // MARK: - Public
    // MARK: - Private
}
