//
//  ReplacedFile.swift
//  ForgeService
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// The one file a value is kept in, for as long as this lives no one else's: two
/// that each hold the value would write over what the other kept.
public struct ReplacedFile<Value: Codable> {
    // MARK: - Property
    private let path: String
    private let name: String
    private let lock: FileLock
    
    // MARK: - Initializer
    /// `name` is what an error calls the value. Throws where another holds the file.
    public init(path: String, name: String) throws {
        self.path = path
        self.name = name
        
        // Beside the file, since a write puts another file in its place.
        let lockPath = path + ".lock"
        let lock: FileLock?
        
        do {
            lock = try FileLock(path: lockPath)
        } catch {
            throw ReplacedFileError.unwritable(name: name, path: path, reason: "lock \(lockPath): \(error)")
        }
        
        guard let lock else { throw ReplacedFileError.held(name: name, path: path) }
        
        self.lock = lock
    }
    
    // MARK: - Public
    /// Nil where there is no file. A file that does not read is an error, so
    /// that what it holds is not written over.
    public func read() throws -> Value? {
        do {
            return try Wire().value(Value.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw ReplacedFileError.unreadable(name: name, path: path, reason: "\(error)")
        }
    }
    
    public func write(_ value: Value) throws {
        try FileReplacement(name: name, path: path, draft: path + ".draft").write(try Wire().data(from: value))
    }
    
    // MARK: - Private
}
