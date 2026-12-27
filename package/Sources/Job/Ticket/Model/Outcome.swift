//
//  Outcome.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// How a run ended.
public enum Outcome: Equatable, Sendable {
    case returned(at: Date)
    case failed(at: Date, RunFailure)
    /// It is over, and nobody knows more.
    case unknown
}
