//
//  FileLock.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Darwin

// A file held by one owner at a time, for as long as the owner keeps this.
// The system lets go of it with the process, however that ends. The file
// itself stays, since removing it would let two owners hold two files.
final class FileLock: Sendable {
    // MARK: - Property
    private let descriptor: Int32

    // MARK: - Initializer
    // Nil where another owner holds the file.
    init?(at url: URL) throws {
        let descriptor = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)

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
        // A process being spawned holds a copy of the descriptor until it execs, and the
        // file with it, so closing alone can let go of it late.
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }
}
