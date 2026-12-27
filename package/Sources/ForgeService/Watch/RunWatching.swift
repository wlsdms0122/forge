//
//  RunWatching.swift
//  ForgeService
//
//  Created by JSilver on 12/28/26.
//

/// A service that keeps what runs did, and tells whether they are over.
/// `WatchingServiceHost` runs it.
public protocol RunWatching: Service {
    /// Whether the answer to the request tells of runs. The service is then told
    /// how all of them stand before it takes the request.
    func tellsOfRuns(_ request: Request, to sender: Sender) -> Bool
    /// Every run forge knows. One the service was sent something from before and
    /// that is not among them is over, and nobody knows how it ended.
    mutating func settle(_ runs: [Run]) throws
    /// A run has ended.
    mutating func end(_ run: Run) throws
}
