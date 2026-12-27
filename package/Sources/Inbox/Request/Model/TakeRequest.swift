//
//  TakeRequest.swift
//  Inbox
//
//  Created by JSilver on 12/27/26.
//

public struct TakeRequest: Equatable, Sendable {
    // MARK: - Property
    public let group: String
    
    // MARK: - Initializer
    public init(group: String) {
        self.group = group
    }
    
    // MARK: - Public
    // MARK: - Private
}
