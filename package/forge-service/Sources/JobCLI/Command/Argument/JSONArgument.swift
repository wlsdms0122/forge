//
//  JSONArgument.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ArgumentParser
import Foundation

/// The JSON a flag is given.
struct JSONArgument<Value: Decodable> {
    // MARK: - Property
    let value: Value
    
    // MARK: - Initializer
    init(_ text: String, of flag: String) throws {
        do {
            self.value = try JSONDecoder().decode(Value.self, from: Data(text.utf8))
        } catch {
            throw ValidationError("\(flag) does not read: \(error)")
        }
    }
    
    // MARK: - Public
    // MARK: - Private
}
