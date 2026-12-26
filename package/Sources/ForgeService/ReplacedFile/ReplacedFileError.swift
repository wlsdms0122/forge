//
//  ReplacedFileError.swift
//  ForgeService
//
//  Created by JSilver on 12/25/26.
//

enum ReplacedFileError: Error, Equatable, CustomStringConvertible {
    case held(name: String, path: String)
    case unreadable(name: String, path: String, reason: String)
    case unwritable(name: String, path: String, reason: String)
    
    // MARK: - Property
    var description: String {
        switch self {
        case let .held(name, path):
            "the \(name) at \(path) is kept by another process, which is still running"
        
        case let .unreadable(name, path, reason):
            "the \(name) at \(path) does not read, and is left as it is: \(reason)"
        
        case let .unwritable(name, path, reason):
            "the \(name) cannot be written to \(path): \(reason)"
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
