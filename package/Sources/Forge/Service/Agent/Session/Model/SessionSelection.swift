//
//  SessionSelection.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// Which session an invoke speaks through, where it is not one of its own.
enum SessionSelection: Sendable, Equatable {
    // The session of the invoke around this one, or one of its own where there is none.
    case shared
    // The kept session of this name.
    case named(SessionName)
}
