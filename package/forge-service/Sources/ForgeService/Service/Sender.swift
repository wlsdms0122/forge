//
//  Sender.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

/// Where a call came from, as forge's envelope says it.
public struct Sender: Decodable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case principal
        case runID = "run_id"
        case rootID = "root_id"
        case origin
    }
    
    // MARK: - Property
    /// Who sent it, as forge knows them.
    public let principal: String
    /// Empty where no run sent it.
    public let runID: String
    /// The run at the top of the tree the sending run is in, nil where no run sent it.
    public let rootID: String?
    public let origin: Origin
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
