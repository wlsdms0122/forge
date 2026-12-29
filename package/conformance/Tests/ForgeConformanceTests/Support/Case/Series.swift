//
//  Series.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// The specification, from which every case of a spec that no other supersedes
/// is asked.
enum Series {
    // MARK: - Property
    static let specification = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../../../../../spec")
        .standardizedFileURL
    
    /// Parts of the paths of the only cases to ask, where whoever runs them
    /// says so.
    private static let chosen = ProcessInfo.processInfo.environment["FORGE_CONFORMANCE_ONLY"]?
        .split(separator: " ")
        .map(String.init) ?? []
    
    // MARK: - Initializer
    // MARK: - Public
    static func files() throws -> [URL] {
        let folders = try FileManager.default.contentsOfDirectory(at: specification, includingPropertiesForKeys: nil)
        let specs = folders.flatMap { folder in
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        }
        
        return try specs
            .filter { spec in
                guard let text = try? String(contentsOf: spec.appending(path: "SPEC.md"), encoding: .utf8) else {
                    return false
                }
                
                return !text.contains("\nSuperseded-By:")
            }
            .flatMap { spec in
                let folder = spec.appending(path: "conformance")
                
                guard FileManager.default.fileExists(atPath: folder.path()) else { return [URL]() }
                
                return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            }
            .filter { file in file.lastPathComponent.hasSuffix(".case.yaml") }
            .filter { file in chosen.isEmpty || chosen.contains { part in file.path().contains(part) } }
            .sorted { left, right in left.path() < right.path() }
    }
    
    static func cases() throws -> [Case] {
        try files().map(Case.init(contentsOf:))
    }
    
    // MARK: - Private
}
