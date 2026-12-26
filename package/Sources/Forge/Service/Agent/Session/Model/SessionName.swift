//
//  SessionName.swift
//  Forge
//
//  Created by JSilver on 11/22/26.
//

import Foundation

// The name of a kept session: path components of [A-Za-z0-9._-] joined by
// '/', held in lowercase. Spellings that differ only in case are one name,
// as they are one path on a volume that ignores case.
struct SessionName: Sendable, Hashable, CustomStringConvertible {
    // MARK: - Property
    // What a record's file ends in. No component ends in it, so no name's
    // record sits where another name's directory would.
    static let recordExtension = "json"
    // A file name holds 255 bytes, and a record's ends in ".json".
    static let maximumComponentLength = 250
    
    let rawValue: String
    
    var description: String { rawValue }
    
    // MARK: - Initializer
    init(_ text: String) throws {
        let name = text.lowercased()
        let components = name.split(separator: "/", omittingEmptySubsequences: false)
        // Lowercasing makes an ASCII letter of some that are none.
        let isSafe = text.allSatisfy(\.isASCII) && components.allSatisfy { component in
            !component.isEmpty
                && component.utf8.count <= Self.maximumComponentLength
                && !component.hasPrefix(".")
                && !component.hasSuffix(".\(Self.recordExtension)")
                && component.allSatisfy { character in
                    character.isLetter || character.isNumber || character == "." || character == "_" || character == "-"
                }
        }
        
        guard isSafe else { throw SessionStoreError.invalidName(text) }
        
        self.rawValue = name
    }
    
    // MARK: - Public
    // MARK: - Private
}
