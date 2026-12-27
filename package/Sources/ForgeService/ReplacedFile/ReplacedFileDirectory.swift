//
//  ReplacedFileDirectory.swift
//  ForgeService
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// A directory with a file of its own for each value, for as long as this lives
/// no one else's. A date is read again as the one that was written, whole.
public struct ReplacedFileDirectory<Value: Codable> {
    public struct Content {
        // MARK: - Property
        /// By the name of the file, without its extension.
        public let values: [String: Value]
        /// The names of the files that do not read. They are left as they are.
        public let unreadable: [String]
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    private static var pathExtension: String { "json" }
    
    private let path: String
    private let name: String
    private let lock: FileLock
    private let wire = Wire(precision: .exact)
    
    // MARK: - Initializer
    /// Makes the directory where there is none. `name` is what an error calls a
    /// value. Throws where another holds the directory.
    public init(path: String, name: String) throws {
        self.path = path
        self.name = name
        
        let lock: FileLock?
        
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            
            lock = try FileLock(path: path + "/.lock")
        } catch {
            throw ReplacedFileError.unwritable(name: name, path: path, reason: "lock it: \(error)")
        }
        
        guard let lock else { throw ReplacedFileError.held(name: name, path: path) }
        
        self.lock = lock
    }
    
    // MARK: - Public
    public func read() throws -> Content {
        var values: [String: Value] = [:]
        var unreadable: [String] = []
        
        for file in try FileManager.default.contentsOfDirectory(atPath: path) {
            let url = URL(fileURLWithPath: file)
            
            guard url.pathExtension == Self.pathExtension, !file.hasPrefix(".") else { continue }
            
            let name = url.deletingPathExtension().lastPathComponent
            
            do {
                values[name] = try wire.value(Value.self, from: Data(contentsOf: self.url(of: name)))
            } catch {
                unreadable.append(name)
            }
        }
        
        return Content(values: values, unreadable: unreadable)
    }
    
    /// Whole or not at all, as `ReplacedFile` writes.
    public func write(_ value: Value, as fileName: String) throws {
        // One name for every draft: with a suffix, the longest name of a file would be too long.
        try FileReplacement(name: name, path: url(of: fileName).path, draft: path + "/.draft")
            .write(try wire.data(from: value))
    }
    
    public func remove(_ fileName: String) throws {
        do {
            try FileManager.default.removeItem(at: url(of: fileName))
        } catch {
            throw ReplacedFileError.unwritable(name: name, path: url(of: fileName).path, reason: "\(error)")
        }
    }
    
    // MARK: - Private
    private func url(of name: String) -> URL {
        URL(fileURLWithPath: path).appendingPathComponent(name + "." + Self.pathExtension)
    }
}
