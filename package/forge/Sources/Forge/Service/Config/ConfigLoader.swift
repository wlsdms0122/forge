//
//  ConfigLoader.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import TOMLKit

enum ConfigLoader {
    struct PartialConfig {
        // MARK: - Property
        var providers: [PartialProvider]?
        var permissions: [String: [BackendKind: [String]]] = [:]
        var services: [PartialService]?
        var workingDirectory: String?
        var policyDirectory: String?
        var logJSONL: String?
        var errorLog: String?
        var logMaximumBytes: Int?
        var interceptors: PartialInterceptors = PartialInterceptors()
        var pool: PartialPool = PartialPool()
        var session: PartialSession = PartialSession()
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct PartialInterceptors {
        // MARK: - Property
        var logging: Bool?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct PartialProvider {
        // MARK: - Property
        var name: String
        var kind: String?
        var settings: [String: String] = [:]
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct PartialService {
        // MARK: - Property
        var name: String
        var command: [String] = []
        var workingDirectory: String?
        var environment: [String: String] = [:]
        var autoSpawn: Bool?
        var spawnOnSend: Bool?
        var logFile: String?
        var backoffInitialMilliseconds: Int?
        var backoffMaximumMilliseconds: Int?
        var crashLoopLimit: Int?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct PartialPool {
        // MARK: - Property
        var maximumConcurrentSteps: Int?
        var maximumActiveRuns: Int?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct PartialSession {
        // MARK: - Property
        var contextLimit: Int?
        var coldCompactFloor: Int?
        var retentionDays: Int?
        var compactionPrompt: String?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Public
    /// A file the caller named is the one read, so a name with no file behind
    /// it is refused; with none named, the instance's own is read if it is there.
    static func resolveConfigPath(_ explicit: String?, instanceHome: URL) throws -> URL? {
        if let explicit {
            let url = URL(fileURLWithPath: explicit)
            
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ConfigError("config \(url.path): no such file")
            }
            
            return url
        }
        
        let candidate = instanceHome.appendingPathComponent("config.toml")
        
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }
    
    static func loadWithSources(
        configPath: String? = nil,
        instanceHome: URL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> ConfigReport {
        try loadResolved(configPath: configPath, instanceHome: instanceHome, environment: environment).report
    }
    
    static func loadResolved(
        configPath: String? = nil,
        instanceHome: URL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> (config: ForgeConfig, report: ConfigReport) {
        let tomlURL = try resolveConfigPath(configPath, instanceHome: instanceHome)
        let fromFile = try tomlURL.map { url in try parse(url) } ?? PartialConfig()
        let config = try build(
            file: fromFile,
            tomlDirectory: tomlURL?.deletingLastPathComponent(),
            instanceHome: instanceHome,
            environment: environment
        )
        
        func source(toml: String?, environmentName: String) -> ConfigSource {
            channelSource(toml: toml, environment: environment, environmentName: environmentName)
        }
        
        var entries: [ConfigReport.Entry] = []
        
        entries.append(
            .init(
                key: "directory.working",
                value: config.workingDirectory?.path ?? "(unset)",
                source: source(toml: fromFile.workingDirectory, environmentName: "FORGE_WORKING_DIRECTORY"),
                isReadAtStart: true
            )
        )
        entries.append(
            .init(
                key: "directory.policy",
                value: config.policyDirectory?.path ?? "(unset)",
                source: source(toml: fromFile.policyDirectory, environmentName: "FORGE_POLICY_DIRECTORY"),
                isReadAtStart: true
            )
        )
        entries.append(
            .init(
                key: "log.jsonl",
                value: config.logJSONL.path,
                source: source(toml: fromFile.logJSONL, environmentName: "FORGE_LOG_JSONL"),
                isReadAtStart: true
            )
        )
        entries.append(
            .init(
                key: "log.error",
                value: config.errorLog.path,
                source: source(toml: fromFile.errorLog, environmentName: "FORGE_ERROR_LOG"),
                isReadAtStart: true
            )
        )
        
        let logMaxSource = try resolveInt(
            toml: fromFile.logMaximumBytes,
            environmentName: "FORGE_LOG_MAXIMUM_BYTES",
            environment: environment,
            isPositive: false,
            builtin: 50 * 1024 * 1024
        ).source
        
        entries.append(
            .init(
                key: "log.maximum_bytes",
                value: String(config.logMaximumBytes),
                source: logMaxSource,
                isReadAtStart: true
            )
        )
        
        let providersSource: ConfigSource = (fromFile.providers?.isEmpty == false)
            ? .toml
            : .builtin
        
        for provider in config.providers {
            let description: String
            
            switch provider.backend {
            case let .claude(executable), let .codex(executable):
                description = "executable=\(executable)"
            
            case let .openAICompatible(endpoint, apiKey):
                description = "endpoint=\(endpoint.absoluteString)"
                    + (apiKey == nil ? "" : "  api_key=(set)")
            }
            
            entries.append(
                .init(
                    key: "provider.\(provider.name)",
                    value: "kind=\(provider.backend.kind.rawValue)  \(description)",
                    source: providersSource,
                    isReadAtStart: false
                )
            )
        }
        
        for permission in config.permissions {
            for kind in BackendKind.allCases {
                guard let words = permission.words[kind] else { continue }
                
                entries.append(
                    .init(
                        key: "permission.\(permission.name).\(kind.rawValue)",
                        value: try Self.text(of: words),
                        source: fromFile.permissions[permission.name]?[kind] == nil ? .builtin : .toml,
                        isReadAtStart: false
                    )
                )
            }
        }
        
        let servicesSource: ConfigSource = (fromFile.services?.isEmpty == false) ? .toml : .none
        
        for service in config.services {
            let command = service.command.joined(separator: " ")
            let workingDirectoryDescription = service.workingDirectory.map { workingDirectory in "  working_directory=\(workingDirectory.path)" } ?? ""
            
            entries.append(
                .init(
                    key: "service.\(service.name)",
                    value: "command=\(command)\(workingDirectoryDescription)"
                        + "  auto_spawn=\(service.autoSpawn)"
                        + "  spawn_on_send=\(service.spawnOnSend)",
                    source: servicesSource,
                    isReadAtStart: false
                )
            )
        }
        
        entries.append(
            .init(
                key: "interceptors.logging",
                value: String(config.interceptors.logging),
                source: fromFile.interceptors.logging != nil ? .toml : .builtin,
                isReadAtStart: true
            )
        )
        
        let poolSource = try resolveInt(
            toml: fromFile.pool.maximumConcurrentSteps,
            environmentName: "FORGE_POOL_MAXIMUM_CONCURRENT_STEPS",
            environment: environment,
            builtin: ForgeConfig.PoolConfig().maximumConcurrentSteps
        ).source
        
        entries.append(
            .init(
                key: "pool.maximum_concurrent_steps",
                value: String(config.pool.maximumConcurrentSteps),
                source: poolSource,
                isReadAtStart: false
            )
        )
        
        let runCapSource = try resolveInt(
            toml: fromFile.pool.maximumActiveRuns,
            environmentName: "FORGE_POOL_MAXIMUM_ACTIVE_RUNS",
            environment: environment,
            builtin: ForgeConfig.PoolConfig().maximumActiveRuns
        ).source
        
        entries.append(
            .init(
                key: "pool.maximum_active_runs",
                value: String(config.pool.maximumActiveRuns),
                source: runCapSource,
                isReadAtStart: false
            )
        )
        
        let contextLimitSource = try resolveInt(
            toml: fromFile.session.contextLimit,
            environmentName: "FORGE_SESSION_CONTEXT_LIMIT",
            environment: environment
        ).source
        
        entries.append(
            .init(
                key: "session.context_limit",
                value: config.session.contextLimit.map(String.init) ?? "(unset)",
                source: contextLimitSource,
                isReadAtStart: false
            )
        )
        
        let coldCompactFloorSource = try resolveInt(
            toml: fromFile.session.coldCompactFloor,
            environmentName: "FORGE_SESSION_COLD_COMPACT_FLOOR",
            environment: environment
        ).source
        
        entries.append(
            .init(
                key: "session.cold_compact_floor",
                value: config.session.coldCompactFloor.map(String.init) ?? "(unset)",
                source: coldCompactFloorSource,
                isReadAtStart: false
            )
        )
        
        let retentionDaysSource = try resolveInt(
            toml: fromFile.session.retentionDays,
            environmentName: "FORGE_SESSION_RETENTION_DAYS",
            environment: environment,
            builtin: ForgeConfig.SessionConfig().retentionDays
        ).source
        
        entries.append(
            .init(
                key: "session.retention_days",
                value: String(config.session.retentionDays),
                source: retentionDaysSource,
                isReadAtStart: true
            )
        )
        
        entries.append(
            .init(
                key: "session.compaction_prompt",
                value: config.session.compactionPrompt?.path ?? "(shipped)",
                source: source(
                    toml: fromFile.session.compactionPrompt,
                    environmentName: "FORGE_SESSION_COMPACTION_PROMPT"
                ),
                isReadAtStart: false
            )
        )
        
        return (config, ConfigReport(tomlPath: tomlURL?.path, entries: entries))
    }
    
    static func parse(_ url: URL) throws -> PartialConfig {
        let file: ConfigTable
        
        do {
            file = ConfigTable(try TOMLTable(string: String(contentsOf: url, encoding: .utf8)))
        } catch {
            throw ConfigError("config \(url.path): \(error)")
        }
        
        var partial = PartialConfig()
        
        try file.admit(["directory", "log", "interceptors", "pool", "session", "provider", "permission", "service"])
        
        if let directory = try file.table("directory") {
            try directory.admit(["working", "policy"])
            
            partial.workingDirectory = try directory.path("working")
            partial.policyDirectory = try directory.path("policy")
        }
        
        if let log = try file.table("log") {
            try log.admit(["jsonl", "error", "maximum_bytes"])
            
            partial.logJSONL = try log.path("jsonl")
            partial.errorLog = try log.path("error")
            partial.logMaximumBytes = try log.int("maximum_bytes")
        }
        
        if let interceptors = try file.table("interceptors") {
            try interceptors.admit(["logging"])
            
            partial.interceptors.logging = try interceptors.bool("logging")
        }
        
        if let pool = try file.table("pool") {
            try pool.admit(["maximum_concurrent_steps", "maximum_active_runs"])
            
            partial.pool.maximumConcurrentSteps = try pool.positiveInt("maximum_concurrent_steps")
            partial.pool.maximumActiveRuns = try pool.positiveInt("maximum_active_runs")
        }
        
        if let session = try file.table("session") {
            try session.admit(["context_limit", "cold_compact_floor", "retention_days", "compaction_prompt"])
            
            partial.session.contextLimit = try session.positiveInt("context_limit")
            partial.session.coldCompactFloor = try session.positiveInt("cold_compact_floor")
            partial.session.retentionDays = try session.positiveInt("retention_days")
            partial.session.compactionPrompt = try session.path("compaction_prompt")
        }
        
        if let providers = try file.table("provider") {
            partial.providers = try providers.tables().map { name, block in try provider(name, block) }
        }
        
        if let permissions = try file.table("permission") {
            for (name, block) in try permissions.tables() { partial.permissions[name] = try permission(block) }
        }
        
        if let services = try file.table("service") {
            partial.services = try services.tables().map { name, block in try service(name, block) }
        }
        
        return partial
    }
    
    static func build(
        file: PartialConfig,
        tomlDirectory: URL?,
        instanceHome: URL,
        environment: [String: String]
    ) throws -> ForgeConfig {
        var skipped: [SkippedTable] = []
        let providers = resolveProviders(file.providers, environment: environment, skipped: &skipped)
        let permissions = try resolvePermissions(file.permissions)
        let anchor = tomlDirectory ?? instanceHome
        let stateDirectory = Instance.stateDirectory(in: instanceHome)
        let logDirectory = instanceHome.appendingPathComponent("log")
        let logJSONL = resolveURLWithDefault(
            cli: nil,
            environmentName: "FORGE_LOG_JSONL",
            environment: environment,
            toml: file.logJSONL,
            anchor: anchor,
            fallback: logDirectory.appendingPathComponent("forge.log.jsonl")
        )
        let errorLog = resolveURLWithDefault(
            cli: nil,
            environmentName: "FORGE_ERROR_LOG",
            environment: environment,
            toml: file.errorLog,
            anchor: anchor,
            fallback: logDirectory.appendingPathComponent("error.log")
        )
        let logMaximumBytes = try resolveInt(
            toml: file.logMaximumBytes,
            environmentName: "FORGE_LOG_MAXIMUM_BYTES",
            environment: environment,
            isPositive: false,
            builtin: 50 * 1024 * 1024
        ).value
        
        func directory(_ environmentName: String, _ toml: String?, _ name: String) -> URL {
            resolveURLWithDefault(
                cli: nil,
                environmentName: environmentName,
                environment: environment,
                toml: toml,
                anchor: anchor,
                fallback: instanceHome.appendingPathComponent(name)
            )
        }
        
        let workingDirectory = directory("FORGE_WORKING_DIRECTORY", file.workingDirectory, "document")
        let policyDirectory = directory("FORGE_POLICY_DIRECTORY", file.policyDirectory, "policy")
        
        let defaultInterceptors = ForgeConfig.InterceptorToggles()
        let interceptors = ForgeConfig.InterceptorToggles(
            logging: file.interceptors.logging ?? defaultInterceptors.logging
        )
        
        let defaultPool = ForgeConfig.PoolConfig()
        let poolMax = try resolveInt(
            toml: file.pool.maximumConcurrentSteps,
            environmentName: "FORGE_POOL_MAXIMUM_CONCURRENT_STEPS",
            environment: environment,
            builtin: defaultPool.maximumConcurrentSteps
        ).value
        let runCap = try resolveInt(
            toml: file.pool.maximumActiveRuns,
            environmentName: "FORGE_POOL_MAXIMUM_ACTIVE_RUNS",
            environment: environment,
            builtin: defaultPool.maximumActiveRuns
        ).value
        let pool = ForgeConfig.PoolConfig(maximumConcurrentSteps: poolMax, maximumActiveRuns: runCap)
        
        let defaultSession = ForgeConfig.SessionConfig()
        let session = ForgeConfig.SessionConfig(
            contextLimit: try resolveInt(
                toml: file.session.contextLimit,
                environmentName: "FORGE_SESSION_CONTEXT_LIMIT",
                environment: environment
            ).value,
            coldCompactFloor: try resolveInt(
                toml: file.session.coldCompactFloor,
                environmentName: "FORGE_SESSION_COLD_COMPACT_FLOOR",
                environment: environment
            ).value,
            retentionDays: try resolveInt(
                toml: file.session.retentionDays,
                environmentName: "FORGE_SESSION_RETENTION_DAYS",
                environment: environment,
                builtin: defaultSession.retentionDays
            ).value,
            compactionPrompt: resolveURL(
                environmentName: "FORGE_SESSION_COMPACTION_PROMPT",
                environment: environment,
                toml: file.session.compactionPrompt,
                anchor: anchor
            )
        )
        
        let services: [ServiceConfig] = (file.services ?? []).compactMap { service in
            guard !service.command.isEmpty else {
                skipped.append(
                    SkippedTable(
                        table: "service.\(service.name)",
                        reason: "'command' (non-empty string array) required"
                    )
                )
                
                return nil
            }
            
            let spawnOnSend = service.spawnOnSend ?? false
            let defaultRestart = ServiceConfig.RestartPolicy()
            let restart = ServiceConfig.RestartPolicy(
                backoffInitial: service.backoffInitialMilliseconds.map { milliseconds in
                    .milliseconds(milliseconds)
                } ?? defaultRestart.backoffInitial,
                backoffMax: service.backoffMaximumMilliseconds.map { milliseconds in
                    .milliseconds(milliseconds)
                } ?? defaultRestart.backoffMax,
                crashLoopLimit: service.crashLoopLimit ?? defaultRestart.crashLoopLimit
            )
            
            var command = service.command
            
            if command[0].contains("/"), !command[0].hasPrefix("/") {
                command[0] = resolveURL(command[0], anchor: anchor).path
            }
            
            return ServiceConfig(
                name: service.name,
                command: command,
                workingDirectory: service.workingDirectory.map { workingDirectory in resolveURL(workingDirectory, anchor: anchor) },
                environment: service.environment,
                autoSpawn: service.autoSpawn ?? !spawnOnSend,
                spawnOnSend: spawnOnSend,
                logFile: service.logFile.map { logFile in resolveURL(logFile, anchor: anchor) },
                restart: restart
            )
        }
        
        return ForgeConfig(
            stateDirectory: stateDirectory,
            logJSONL: logJSONL,
            errorLog: errorLog,
            logMaximumBytes: logMaximumBytes,
            providers: providers,
            permissions: permissions,
            workingDirectory: workingDirectory,
            policyDirectory: policyDirectory,
            services: services,
            interceptors: interceptors,
            pool: pool,
            session: session,
            skipped: skipped
        )
    }
    
    // MARK: - Private
    /// The name of a table goes into a path or a variable, so it is written as
    /// the name of an instance is.
    private static func requireName(_ name: String, of table: String) throws {
        guard name.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil, name != ".", name != ".." else {
            throw ConfigError("config [\(table).\(name)]: a name is letters, digits, '.', '_' and '-'")
        }
    }
    
    /// Every key but `kind` is a setting, which the provider's kind admits.
    private static func provider(_ name: String, _ block: ConfigTable) throws -> PartialProvider {
        try requireName(name, of: "provider")
        
        var provider = PartialProvider(name: name)
        
        for key in block.keys {
            let value = try block.string(key)
            
            if key == "kind" { provider.kind = value } else { provider.settings[key] = value }
        }
        
        return provider
    }
    
    private static func permission(_ block: ConfigTable) throws -> [BackendKind: [String]] {
        try block.admit(BackendKind.allCases.map(\.rawValue))
        
        var words: [BackendKind: [String]] = [:]
        
        for kind in BackendKind.allCases { words[kind] = try block.strings(kind.rawValue) }
        
        return words
    }
    
    private static func service(_ name: String, _ block: ConfigTable) throws -> PartialService {
        try requireName(name, of: "service")
        
        try block.admit([
            "command",
            "working_directory",
            "environment",
            "auto_spawn",
            "spawn_on_send",
            "log_file",
            "restart_backoff_initial_milliseconds",
            "restart_backoff_maximum_milliseconds",
            "restart_crash_loop_limit"
        ])
        
        var service = PartialService(name: name)
        
        service.command = try block.strings("command") ?? []
        service.workingDirectory = try block.path("working_directory")
        service.autoSpawn = try block.bool("auto_spawn")
        service.spawnOnSend = try block.bool("spawn_on_send")
        service.logFile = try block.path("log_file")
        service.backoffInitialMilliseconds = try block.positiveInt("restart_backoff_initial_milliseconds")
        service.backoffMaximumMilliseconds = try block.positiveInt("restart_backoff_maximum_milliseconds")
        service.crashLoopLimit = try block.positiveInt("restart_crash_loop_limit")
        
        if let environment = try block.table("environment") {
            for key in environment.keys { service.environment[key] = try environment.string(key) }
        }
        
        return service
    }
    
    private static func resolveProviders(
        _ fromToml: [PartialProvider]?,
        environment: [String: String],
        skipped: inout [SkippedTable]
    ) -> [ProviderConfig] {
        guard let fromToml, !fromToml.isEmpty else {
            return [ProviderConfig(name: "claude", backend: .claude(executable: "claude"))]
        }
        
        return fromToml.compactMap { provider in
            let apiKey = environment["FORGE_PROVIDER_\(provider.name.uppercased())_API_KEY"]
            
            do throws(ProviderDeclarationError) {
                return try ProviderConfig(
                    name: provider.name,
                    kind: provider.kind,
                    settings: provider.settings,
                    apiKey: apiKey?.isEmpty == false ? apiKey : nil
                )
            } catch {
                skipped.append(SkippedTable(table: "provider.\(provider.name)", reason: error.message))
                
                return nil
            }
        }
    }
    
    /// The names the binary ships and the file's, by name. A kind the file
    /// writes under a shipped name stands in place of the shipped one.
    private static func resolvePermissions(
        _ fromToml: [String: [BackendKind: [String]]]
    ) throws -> [Permission] {
        try Permission.shipped
            .merging(fromToml) { shipped, written in shipped.merging(written) { _, word in word } }
            .sorted { left, right in left.key < right.key }
            .map { name, words in
                do throws(PermissionDeclarationError) {
                    return try Permission(name: name, words: words)
                } catch {
                    throw ConfigError("config [permission.\(name)]: \(error.message)")
                }
            }
    }
    
    /// The array as the file would write it.
    private static func text(of words: [String]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        
        return String(decoding: try encoder.encode(words), as: UTF8.self)
    }
    
    private static func resolveInt(
        toml: Int?,
        environmentName: String,
        environment: [String: String],
        isPositive: Bool = true,
        builtin: Int
    ) throws -> (value: Int, source: ConfigSource) {
        let resolved = try resolveInt(
            toml: toml,
            environmentName: environmentName,
            environment: environment,
            isPositive: isPositive
        )
        
        return (resolved.value ?? builtin, resolved.source)
    }
    
    private static func resolveInt(
        toml: Int?,
        environmentName: String,
        environment: [String: String],
        isPositive: Bool = true
    ) throws -> (value: Int?, source: ConfigSource) {
        let written = try environment[environmentName]
            .flatMap { raw in raw.isEmpty ? nil : raw }
            .map { raw in
                guard let value = Int(raw), value > 0 || !isPositive else {
                    throw ConfigError(
                        "\(environmentName) must be \(isPositive ? "a positive" : "an") integer, given '\(raw)'"
                    )
                }
                
                return value
            }
        
        if let toml { return (toml, .toml) }
        if let written { return (written, .environment(environmentName)) }
        
        return (nil, .builtin)
    }
    
    private static func channelSource(
        toml: String?,
        environment: [String: String],
        environmentName: String
    ) -> ConfigSource {
        if toml != nil { return .toml }
        if let value = environment[environmentName], !value.isEmpty { return .environment(environmentName) }
        
        return .builtin
    }
    
    private static func resolveURLWithDefault(
        cli: String?,
        environmentName: String,
        environment: [String: String],
        toml: String?,
        anchor: URL,
        fallback: URL
    ) -> URL {
        if let cli, !cli.isEmpty { return resolveURL(cli, anchor: anchor) }
        
        return resolveURL(
            environmentName: environmentName,
            environment: environment,
            toml: toml,
            anchor: anchor
        ) ?? fallback
    }
    
    /// The file a setting names, where the toml or the environment names one.
    private static func resolveURL(
        environmentName: String,
        environment: [String: String],
        toml: String?,
        anchor: URL
    ) -> URL? {
        let named = toml ?? environment[environmentName].flatMap { value in value.isEmpty ? nil : value }
        
        return named.map { path in resolveURL(path, anchor: anchor) }
    }
    
    private static func resolveURL(_ raw: String, anchor: URL) -> URL {
        let expanded = (raw as NSString).expandingTildeInPath
        
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded)
        }
        
        return URL(fileURLWithPath: expanded, relativeTo: anchor).standardizedFileURL
    }
}
