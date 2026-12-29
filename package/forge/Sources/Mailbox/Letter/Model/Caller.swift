//
//  Caller.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

/// Who called the mailbox, as far as that is known for certain.
public struct Caller: Codable, Equatable, Sendable {
    // MARK: - Property
    /// Nil where no run called, and so is `root`.
    public let run: String?
    /// The run at the top of the tree `run` is in.
    public let root: String?
    public let origin: Origin
    
    // MARK: - Initializer
    public init(run: String?, root: String?, origin: Origin) {
        self.run = run
        self.root = root
        self.origin = origin
    }
    
    // MARK: - Public
    // MARK: - Private
}
