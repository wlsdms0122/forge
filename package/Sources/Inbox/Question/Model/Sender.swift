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
    /// Two senders outside every run share no root.
    func requireOtherRoot(than asker: Sender) throws(Refusal) {
        guard let rootID, rootID == asker.rootID else { return }
        
        throw .sameRoot(rootID: rootID)
    }
    
    // MARK: - Private
}
