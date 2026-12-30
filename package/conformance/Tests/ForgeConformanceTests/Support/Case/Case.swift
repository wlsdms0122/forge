//
//  Case.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation
import Yams

/// One rule of the specification as data: an instance, what is done to it and
/// what has to come of it.
struct Case: Sendable, CustomStringConvertible {
    // MARK: - Property
    static let suffix = ".case.yaml"
    
    let name: String
    let note: String
    let setting: Setting
    let steps: [Step]
    
    var description: String { name }
    
    // MARK: - Initializer
    init(contentsOf file: URL) throws {
        do {
            guard let node = try Yams.compose(yaml: String(contentsOf: file, encoding: .utf8)) else {
                throw ConformanceError("the file is empty")
            }
            
            let entries = try node.entries(of: ["name", "note", "steps"] + Setting.names)
            
            guard case let .sequence(steps)? = entries["steps"] else { throw ConformanceError("a case has `steps`") }
            
            self.name = try entries["name"]?.text() ?? ""
            self.note = try entries["note"]?.text() ?? ""
            self.setting = try Setting(entries)
            self.steps = try steps.map(Step.init)
        } catch {
            throw ConformanceError("\(file.lastPathComponent): \(error)")
        }
    }
    
    // MARK: - Public
    // MARK: - Private
}
