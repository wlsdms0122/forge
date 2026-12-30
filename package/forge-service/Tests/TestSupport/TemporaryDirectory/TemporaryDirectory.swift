//
//  TemporaryDirectory.swift
//  TestSupport
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// A directory of one test, gone with it.
public final class TemporaryDirectory: Sendable {
    // MARK: - Property
    public let url: URL
    
    // MARK: - Initializer
    public init() throws {
        self.url = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-\(UUID().uuidString.prefix(8))", isDirectory: true)
        
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    
    // MARK: - Public
    public func path(_ name: String) -> String {
        url.appendingPathComponent(name).path
    }
    
    // MARK: - Private
    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}
