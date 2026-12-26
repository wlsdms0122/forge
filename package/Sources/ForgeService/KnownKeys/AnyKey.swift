//
//  AnyKey.swift
//  ForgeService
//
//  Created by JSilver on 12/25/26.
//

/// A key of an object, whatever it is.
struct AnyKey: CodingKey {
    // MARK: - Property
    let stringValue: String
    let intValue: Int? = nil
    
    // MARK: - Initializer
    init(stringValue: String) {
        self.stringValue = stringValue
    }
    
    init?(intValue: Int) {
        return nil
    }
    
    // MARK: - Public
    // MARK: - Private
}
