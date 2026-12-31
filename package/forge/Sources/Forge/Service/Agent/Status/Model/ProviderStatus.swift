//
//  ProviderStatus.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The observed status of one configured provider.
struct ProviderStatus: Sendable, Equatable {
    // MARK: - Property
    let name: String
    let kind: BackendKind
    let installation: ProviderSection<BackendInstallation>
    let login: ProviderSection<BackendLogin>
    let quota: ProviderSection<QuotaSnapshot>
    
    // MARK: - Initializer
    init(
        name: String,
        kind: BackendKind,
        installation: ProviderSection<BackendInstallation> = .unsupported,
        login: ProviderSection<BackendLogin> = .unsupported,
        quota: ProviderSection<QuotaSnapshot> = .unsupported
    ) {
        self.name = name
        self.kind = kind
        self.installation = installation
        self.login = login
        self.quota = quota
    }
    
    // MARK: - Public
    func json() -> JSONValue {
        [
            "name": .string(name),
            "kind": .string(kind.rawValue),
            "installation": Self.json(installation),
            "login": Self.json(login),
            "quota": Self.json(quota)
        ]
    }
    
    // MARK: - Private
    private static func json(_ section: ProviderSection<BackendInstallation>) -> JSONValue {
        var object: [String: JSONValue] = [
            "state": .string(section.state.rawValue)
        ]
        
        if let value = section.value {
            object["observed_at"] = .string(ISO8601.string(value.observedAt))
            object["installed"] = .bool(value.installed)
            
            if let version = value.version { object["version"] = .string(version) }
            if !value.native.isEmpty { object["native"] = .object(value.native) }
        }
        
        if let error = section.error { object["error"] = error.json() }
        
        return .object(object)
    }
    
    private static func json(_ section: ProviderSection<BackendLogin>) -> JSONValue {
        var object: [String: JSONValue] = [
            "state": .string(section.state.rawValue)
        ]
        
        if let value = section.value {
            object["observed_at"] = .string(ISO8601.string(value.observedAt))
            object["logged_in"] = .bool(value.loggedIn)
            
            if let plan = value.plan { object["plan"] = .string(plan) }
            if let expiresAt = value.expiresAt { object["expires_at"] = .string(ISO8601.string(expiresAt)) }
            if !value.native.isEmpty { object["native"] = .object(value.native) }
        }
        
        if let error = section.error { object["error"] = error.json() }
        
        return .object(object)
    }
    
    private static func json(_ section: ProviderSection<QuotaSnapshot>) -> JSONValue {
        var object: [String: JSONValue] = [
            "state": .string(section.state.rawValue)
        ]
        
        if let value = section.value {
            let snapshotObserved = ISO8601.string(value.observedAt)
            object["observed_at"] = .string(snapshotObserved)
            object["groups"] = .array(value.groups.map { group in
                var fields: [String: JSONValue] = [
                    "windows": .array(group.windows.map { entry in
                        var windowFields: [String: JSONValue] = [
                            "window": .string(entry.window)
                        ]
                        
                        if let remaining = entry.remaining { windowFields["remaining"] = .double(remaining) }
                        if let resetsAt = entry.resetsAt { windowFields["resets_at"] = .string(ISO8601.string(resetsAt)) }
                        
                        if let entryObserved = entry.observedAt.map(ISO8601.string), entryObserved != snapshotObserved {
                            windowFields["observed_at"] = .string(entryObserved)
                        }
                        
                        return .object(windowFields)
                    })
                ]
                
                if let name = group.name { fields["name"] = .string(name) }
                
                return .object(fields)
            })
            
            if !value.native.isEmpty { object["native"] = .object(value.native) }
        }
        
        if let error = section.error { object["error"] = error.json() }
        
        return .object(object)
    }
}
