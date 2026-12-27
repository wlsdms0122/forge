//
//  Author+Testing.swift
//  JobTests
//
//  Created by JSilver on 12/28/26.
//

@testable import Job

extension Author {
    static let person = Author(principal: "admin", run: nil)
    
    static func run(_ id: String) -> Author {
        Author(principal: "workflow:a.yaml", run: id)
    }
}
