//
//  ObservedFile.swift
//  Forge
//
//  Created by JSilver on 10/25/26.
//

import Foundation

// A scanned file with the file its links lead to, itself where it is no
// link, and when that file last changed.
struct ObservedFile: Equatable {
    // MARK: - Property
    let file: ScannedFile
    let target: URL
    let mtime: Date
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
