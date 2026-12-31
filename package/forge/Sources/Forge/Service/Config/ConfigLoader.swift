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
        /// The file it was read from.
        var file: URL?
        var providers: [PartialProvider]?
        var permissions: [String: [BackendKind: [String]]] = [:]
        var services: [ServiceTable]?
        var schedules: [ScheduleTable] = []
        var packages: [PartialPackage] = []
        var packageDirectory: String?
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
    
    struct PartialPackage {
        // MARK: - Property
        var name: String
        var enabled: Bool?
        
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
        var defaultModel: String?
        var contextLimit: Int?
        var coldCompactFloor: Int?
        var retentionDays: Int?
        var compactionPrompt: String?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    /// The folder of the packages that ship: `lib/forge/package` beside the
    /// folder the binary itself is in.
    static let shippedPackages = SubprocessEnv.executable
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("lib/forge/package", isDirectory: true)
    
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
    
    /// The packages of a daemon are those it started with. `inForce` hands
    /// them to a read that comes later, which takes what they declare and what
    /// was wrong with them, and tells of the packages found by then alone.
    static func loadResolved(
        configPath: String? = nil,
        instanceHome: URL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        shippedPackages: URL = shippedPackages,
        inForce: PackageSet? = nil
    ) throws -> (config: ForgeConfig, report: ConfigReport) {
        let tomlURL = try resolveConfigPath(configPath, instanceHome: instanceHome)
        let fromFile = try tomlURL.map { url in try parse(url) } ?? PartialConfig()
        let config = try build(
            file: fromFile,
            tomlDirectory: tomlURL?.deletingLastPathComponent(),
            instanceHome: instanceHome,
            environment: environment,
            shippedPackages: shippedPackages,
            inForce: inForce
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
            case let .claude(executable), let .codex(executable), let .antigravity(executable):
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
        
        entries.append(
            .init(
                key: "directory.package",
                value: config.packageDirectory.path,
                source: source(toml: fromFile.packageDirectory, environmentName: "FORGE_PACKAGE_DIRECTORY"),
                isReadAtStart: true
            )
        )
        
        let packages = config.packages.packages.map { package in (name: package.name, value: package.directory.path) }
            + config.packages.disabled.map { name in (name: name, value: "(off)") }
        
        for package in packages.sorted(by: { left, right in left.name < right.name }) {
            entries.append(
                .init(
                    key: "package.\(package.name)",
                    value: package.value,
                    source: fromFile.packages.contains { written in written.name == package.name } ? .toml : .builtin,
                    isReadAtStart: true
                )
            )
        }
        
        let written = Set((fromFile.services ?? []).filter(\.hasCommand).map(\.name))
        
        for service in config.services {
            let command = service.command.joined(separator: " ")
            let workingDirectoryDescription = service.workingDirectory.map { workingDirectory in "  working_directory=\(workingDirectory.path)" } ?? ""
            
            entries.append(
                .init(
                    key: "service.\(service.name)",
                    value: "command=\(command)\(workingDirectoryDescription)"
                        + "  auto_spawn=\(service.autoSpawn)"
                        + "  spawn_on_send=\(service.spawnOnSend)",
                    source: written.contains(service.name)
                        ? .toml
                        : (inForce ?? config.packages).declaring(service.name).first
                            .map { package in .package(package.name) } ?? .none,
                    isReadAtStart: false
                )
            )
        }
        
        for declared in config.schedules.schedules {
            entries.append(
                .init(
                    key: "schedule.\(declared.schedule.id)",
                    value: "workflow=\(declared.schedule.workflow)  \(declared.schedule.trigger.summary)"
                        + "  concurrency=\(declared.schedule.concurrency.rawValue)",
                    source: declared.package.map(ConfigSource.package) ?? .toml,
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
        
        entries.append(
            .init(
                key: "session.default_model",
                value: config.session.defaultModel?.spelling ?? "(unset)",
                source: source(
                    toml: fromFile.session.defaultModel,
                    environmentName: "FORGE_SESSION_DEFAULT_MODEL"
                ),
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
        
        return (config, ConfigReport(tomlPath: tomlURL?.path, entries: entries, skipped: config.skipped))
    }
    
    static func parse(_ url: URL) throws -> PartialConfig {
        let file: ConfigTable
        
        do {
            file = ConfigTable(try TOMLTable(string: String(contentsOf: url, encoding: .utf8)))
        } catch {
            throw ConfigError("config \(url.path): \(error)")
        }
        
        var partial = PartialConfig()
        partial.file = url
        
        try file.admit(["directory", "log", "interceptors", "pool", "session", "provider", "permission", "service", "schedule", "package"])
        
        if let directory = try file.table("directory") {
            try directory.admit(["working", "policy", "package"])
            
            partial.workingDirectory = try directory.path("working")
            partial.policyDirectory = try directory.path("policy")
            partial.packageDirectory = try directory.path("package")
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
            try session.admit(["default_model", "context_limit", "cold_compact_floor", "retention_days", "compaction_prompt"])
            
            partial.session.defaultModel = try session.string("default_model")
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
            partial.services = try services.tables().map { name, block in try ServiceTable(name, block) }
        }
        
        if let schedules = try file.table("schedule") {
            partial.schedules = try schedules.tables().map { name, block in try ScheduleTable(name, block) }
        }
        
        if let packages = try file.table("package") {
            partial.packages = try packages.tables().map { name, block in
                guard Package.isName(name) else {
                    throw block.refusal("'\(name)' is no name of a package")
                }
                
                try block.admit(["enabled"])
                
                return PartialPackage(name: name, enabled: try block.bool("enabled"))
            }
        }
        
        return partial
    }
    
    static func build(
        file: PartialConfig,
        tomlDirectory: URL?,
        instanceHome: URL,
        environment: [String: String],
        shippedPackages: URL = shippedPackages,
        inForce: PackageSet? = nil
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
        let writtenPackageDirectory = resolveURL(
            environmentName: "FORGE_PACKAGE_DIRECTORY",
            environment: environment,
            toml: file.packageDirectory,
            anchor: anchor
        )
        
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
        let defaultModel = try resolveDefaultModel(
            toml: file.session.defaultModel,
            environment: environment,
            providers: providers
        )
        let session = ForgeConfig.SessionConfig(
            defaultModel: defaultModel,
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
        
        let written: [ServiceConfig] = (file.services ?? []).compactMap { service in
            do throws(ServiceDeclarationError) {
                return try service.declared(under: anchor)
            } catch {
                skipped.append(SkippedTable(table: "service.\(service.name)", reason: error.message))
                
                return nil
            }
        }
        
        let packages = packages(
            writtenPackageDirectory,
            or: shippedPackages,
            enabled: Dictionary(uniqueKeysWithValues: file.packages.map { package in
                (package.name, package.enabled ?? true)
            })
        )
        
        skipped += (inForce ?? packages).skipped
        
        let services = seat(written, among: inForce ?? packages, skipped: &skipped)
        var skippedSchedules: Set<String> = []
        let schedules = ScheduleTable.schedules(file.schedules, in: file.file ?? anchor) { name, reason in
            skipped.append(SkippedTable(table: "schedule.\(name)", reason: reason))
            skippedSchedules.insert(name)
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
            packageDirectory: writtenPackageDirectory ?? shippedPackages,
            packages: packages,
            services: services,
            schedules: (inForce ?? packages).schedules(beside: schedules, skipped: skippedSchedules),
            interceptors: interceptors,
            pool: pool,
            session: session,
            skipped: skipped.sorted { left, right in (left.table, left.reason) < (right.table, right.reason) }
        )
    }
    
    // MARK: - Private
    /// Every key but `kind` is a setting, which the provider's kind admits.
    private static func provider(_ name: String, _ block: ConfigTable) throws -> PartialProvider {
        try block.requireName(name)
        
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
    
    /// The packages in the folder that is written, or else in the one that ships,
    /// which may not be there.
    private static func packages(
        _ written: URL?,
        or shipped: URL,
        enabled: [String: Bool]
    ) -> PackageSet {
        let found = PackageLoader(directory: written ?? shipped).load(enabled: enabled)
        var isDirectory: ObjCBool = false
        
        guard
            let written,
            !(FileManager.default.fileExists(atPath: written.path, isDirectory: &isDirectory) && isDirectory.boolValue)
        else {
            return found
        }
        
        let absent = SkippedTable(table: "directory.package", reason: "no folder at \(written.path)")
        
        return PackageSet(packages: found.packages, disabled: found.disabled, skipped: [absent] + found.skipped)
    }
    
    /// One service for each name: the file's, or else that of the one package
    /// that declares it.
    private static func seat(
        _ written: [ServiceConfig],
        among packages: PackageSet,
        skipped: inout [SkippedTable]
    ) -> [ServiceConfig] {
        var services = written
        let names = Set(written.map(\.name))
        
        for package in packages.packages {
            for service in package.services where !names.contains(service.name) {
                let others = packages.declaring(service.name).map(\.name).filter { name in name != package.name }
                
                guard others.isEmpty else {
                    skipped.append(
                        SkippedTable(
                            table: "package.\(package.name)",
                            reason: "[service.\(service.name)]: declared as well by the package"
                                + " \(others.map { name in "'\(name)'" }.joined(separator: ", "))"
                        )
                    )
                    
                    continue
                }
                
                services.append(service)
            }
        }
        
        return services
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
    
    private static func resolveDefaultModel(
        toml: String?,
        environment: [String: String],
        providers: [ProviderConfig]
    ) throws -> ModelReference? {
        let raw: String
        let origin: String
        
        if let toml {
            raw = toml
            origin = "config [session]: default_model"
        } else if let fromEnvironment = environment["FORGE_SESSION_DEFAULT_MODEL"], !fromEnvironment.isEmpty {
            raw = fromEnvironment
            origin = "FORGE_SESSION_DEFAULT_MODEL"
        } else {
            return nil
        }
        
        let reference: ModelReference
        
        do {
            reference = try ModelReference(raw)
        } catch let error as AgentValidationError {
            throw ConfigError("\(origin): \(error.message)")
        }
        
        guard providers.contains(where: { provider in provider.name == reference.provider }) else {
            let names = providers.map(\.name).sorted().joined(separator: ", ")
            
            throw ConfigError("\(origin): unknown provider '\(reference.provider)' (have: \(names))")
        }
        
        return reference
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
        if let cli, !cli.isEmpty { return ConfigTable.url(cli, under: anchor) }
        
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
        
        return named.map { path in ConfigTable.url(path, under: anchor) }
    }
}
