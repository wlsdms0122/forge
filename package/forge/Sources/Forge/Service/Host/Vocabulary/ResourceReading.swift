//
//  ResourceReading.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

protocol ResourceReading: Sendable {
    func read(_ path: String) async throws -> String
    func data(_ path: String) async throws -> Data
    func locate(_ path: String) async throws -> String
    /// The folder a program runs in where `cwd` is the path or, left out, null.
    func folder(_ path: String?) async throws -> String?
}
