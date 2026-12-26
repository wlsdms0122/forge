//
//  Sender.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

/// Where a request came from.
public struct Sender: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case runID = "run_id"
        case rootID = "root_id"
        case origin
    }
    
    // MARK: - Property
    /// Empty where no run sent it.
    public let runID: String
    /// The run at the top of the tree the sending run is in, nil where no run sent it.
    public let rootID: String?
    public let origin: Origin
    
    // MARK: - Initializer
    public init(runID: String, rootID: String?, origin: Origin) {
        self.runID = runID
        self.rootID = rootID
        self.origin = origin
    }
    
    // MARK: - Public
    /// A question is a person's to settle, and a run is a program.
    func requireOutsideRuns() throws(Refusal) {
        guard runID.isEmpty else { throw .sentByRun(runID: runID) }
    }
    
    // MARK: - Private
}
