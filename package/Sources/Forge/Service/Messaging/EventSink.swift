//
//  EventSink.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

protocol EventSink: Sendable {
    func emit(_ frame: JSONValue) async
    /// Ends the stream for whoever reads it.
    func close() async
    /// Ends the stream at once for a reader that does not read, and leaves out
    /// what still waits to be written to it.
    func disconnect() async
}
