//
//  ScheduleKey+Literal.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge

extension ScheduleKey: ExpressibleByStringLiteral {
    // MARK: - Initializer
    public init(stringLiteral id: String) {
        self.init(id)
    }
}
