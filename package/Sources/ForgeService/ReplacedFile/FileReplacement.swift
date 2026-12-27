//
//  FileReplacement.swift
//  ForgeService
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// The writing of one file whole: the new text is written beside the old one,
/// reaches the disk first, and is then renamed over it.
struct FileReplacement {
    // MARK: - Property
    /// What an error calls the value.
    let name: String
    let path: String
    
    // MARK: - Initializer
    // MARK: - Public
    func write(_ value: some Encodable) throws {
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
