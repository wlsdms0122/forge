//
//  FileLock.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

import Foundation

/// A lock no other holder has while this one lives. The system lets go of it as
/// the process ends, however it ends, and the empty file it is on stays.
final class FileLock {
    // MARK: - Property
    private let descriptor: Int32
    
    // MARK: - Initializer
    /// Nil where another holds it. Throws where the file cannot be opened.
    init?(path: String) throws {
        // Closed in a child, which would hold the lock on past this process.
        let descriptor = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno
            close(descriptor)
            
            guard code == EWOULDBLOCK else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
            
            return nil
        }
        
        self.descriptor = descriptor
    }
    
    // MARK: - Public
    // MARK: - Private
    deinit {
        close(descriptor)
    }
}
