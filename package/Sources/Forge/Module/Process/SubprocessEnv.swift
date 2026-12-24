//
//  SubprocessEnv.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

enum SubprocessEnv {
    static func baseline(accessToken: String?) -> [String: String] {
        var environment: [String: String] = [:]
        
        if let accessToken {
            environment["FORGE_ACCESS_TOKEN"] = accessToken
        }
        
        for (key, value) in forgeBinEnv() { environment[key] = value }
        
        return environment
    }
    
    // The binary's own variables, its folder put first on the given PATH.
    static func forgeBinEnv(
        path: String? = ProcessInfo.processInfo.environment["PATH"]
    ) -> [String: String] {
        let executable = executablePath()
        var environment: [String: String] = ["FORGE_BIN": executable]
        let directory = (executable as NSString).deletingLastPathComponent
        
        if !directory.isEmpty {
            environment["PATH"] = "\(directory):\(path ?? "/usr/bin:/bin")"
        }
        
        return environment
    }
    
    static func executablePath() -> String {
        Bundle.main.executablePath ?? CommandLine.arguments[0]
    }
    
    static func merge(
        baseline: [String: String],
        specOverride: [String: String]?
    ) -> [String: String]? {
        guard let specOverride, !specOverride.isEmpty else {
            return baseline.isEmpty ? nil : baseline
        }
        
        var merged = baseline
        
        for (key, value) in specOverride { merged[key] = value }
        
        return merged.isEmpty ? nil : merged
    }
}
