//
//  SubprocessEnv.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

enum SubprocessEnv {
    /// The file this process runs, through any link, as it was when first asked
    /// for: a link led elsewhere since names another binary.
    static let executable = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0])
        .resolvingSymlinksInPath()
    
    /// Without a token the child is given an empty one, which is refused. Were
    /// it given none, it would ask as the daemon's own user.
    static func baseline(accessToken: String?) -> [String: String] {
        var environment = ["FORGE_ACCESS_TOKEN": accessToken ?? ""]
        
        for (key, value) in forgeBinEnv() { environment[key] = value }
        
        return environment
    }
    
    // The binary's own variables, its folder put first on the given PATH.
    static func forgeBinEnv(
        path: String? = ProcessInfo.processInfo.environment["PATH"]
    ) -> [String: String] {
        [
            "FORGE_BIN": executable.path,
            "PATH": "\(executable.deletingLastPathComponent().path):\(path ?? "/usr/bin:/bin")"
        ]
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
