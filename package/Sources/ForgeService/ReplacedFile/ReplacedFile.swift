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
    
    /// The new text takes the place of the old one whole: it is written beside
    /// it, reaches the disk first, and is then renamed over it.
    public func write(_ value: Value) throws {
        let data = try Wire().data(from: value)
        let draft = path + ".draft"
        // What programs say to each other is for the owner's eyes alone.
        let descriptor = open(draft, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o600)
        
        guard descriptor >= 0 else { throw unwritable("open \(draft)") }
        
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        
        do {
            try handle.write(contentsOf: data)
        } catch {
            throw ReplacedFileError.unwritable(name: name, path: path, reason: "\(error)")
        }
        
        // Not every file system has the barrier.
        guard fcntl(descriptor, F_BARRIERFSYNC) == 0 || fsync(descriptor) == 0 else {
            throw unwritable("sync \(draft)")
        }
        
        guard rename(draft, path) == 0 else { throw unwritable("rename \(draft)") }
    }
    
    // MARK: - Private
    private func unwritable(_ step: String) -> ReplacedFileError {
        .unwritable(name: name, path: path, reason: "\(step): \(String(cString: strerror(errno)))")
    }
}
