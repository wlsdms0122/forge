//
//  ForgeConfig.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct ForgeConfig: Sendable {
    struct InterceptorToggles: Sendable {
        // MARK: - Property
        let logging: Bool
        
        // MARK: - Initializer
        init(logging: Bool = true) {
            self.logging = logging
        }
        
        // MARK: - Public
        // MARK: - Private
    }
    
    struct PoolConfig: Sendable {
        // MARK: - Property
        let maximumConcurrentSteps: Int
        let maximumActiveRuns: Int
        
        // MARK: - Initializer
        init(maximumConcurrentSteps: Int = 10, maximumActiveRuns: Int = 256) {
            self.maximumConcurrentSteps = maximumConcurrentSteps
            self.maximumActiveRuns = maximumActiveRuns
        }
        
        // MARK: - Public
        // MARK: - Private
    }
    
    struct SessionConfig: Sendable {
        // MARK: - Property
        /// The `<provider>[:<model>]` used when an invoke opens a new session without a model.
        let defaultModel: ModelReference?
        /// The conversation size, in tokens, past which a session is compacted
        /// before its next turn; nil leaves the conversation to the backend.
        let contextLimit: Int?
        /// The size past which a session whose cache has expired is compacted
        /// before its next turn; nil leaves the conversation to the backend.
        let coldCompactFloor: Int?
        /// The days a session no invoke uses is kept.
        let retentionDays: Int
        /// The file that holds the prompt Forge's own compaction asks a conversation
        /// for its summary with; nil for the one the binary ships.
        let compactionPrompt: URL?
        
        // MARK: - Initializer
        init(
            defaultModel: ModelReference? = nil,
            contextLimit: Int? = nil,
            coldCompactFloor: Int? = nil,
            retentionDays: Int = 7,
            compactionPrompt: URL? = nil
        ) {
            self.defaultModel = defaultModel
            self.contextLimit = contextLimit
            self.coldCompactFloor = coldCompactFloor
            self.retentionDays = retentionDays
            self.compactionPrompt = compactionPrompt
        }
        
        // MARK: - Public
        /// Forge's compaction with the prompt these settings name.
        func summaryCompaction() throws -> SummaryCompaction {
            guard let file = compactionPrompt else { return SummaryCompaction() }
            
            guard let prompt = try? String(contentsOf: file, encoding: .utf8) else {
                throw ConfigError("config [session]: compaction_prompt \(file.path) does not read as text")
            }
            
            guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ConfigError("config [session]: compaction_prompt \(file.path) holds no prompt")
            }
            
            return SummaryCompaction(request: prompt)
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    let stateDirectory: URL
    let logJSONL: URL
    let errorLog: URL
    let logMaximumBytes: Int
    let providers: [ProviderConfig]
    let permissions: [Permission]
    let workingDirectory: URL?
    let policyDirectory: URL?
    let packageDirectory: URL
    let packages: PackageSet
    let services: [ServiceConfig]
    let schedules: DeclaredSchedules
    let interceptors: InterceptorToggles
    let pool: PoolConfig
    let session: SessionConfig
    let skipped: [SkippedTable]
    
    // MARK: - Initializer
    init(
        stateDirectory: URL,
        logJSONL: URL,
        errorLog: URL,
        logMaximumBytes: Int = 50 * 1024 * 1024,
        providers: [ProviderConfig] = [],
        permissions: [Permission] = [],
        workingDirectory: URL? = nil,
        policyDirectory: URL? = nil,
        packageDirectory: URL = ConfigLoader.shippedPackages,
        packages: PackageSet = PackageSet(),
        services: [ServiceConfig] = [],
        schedules: DeclaredSchedules = DeclaredSchedules(),
        interceptors: InterceptorToggles = InterceptorToggles(),
        pool: PoolConfig = PoolConfig(),
        session: SessionConfig = SessionConfig(),
        skipped: [SkippedTable] = []
    ) {
        self.stateDirectory = stateDirectory
        self.logJSONL = logJSONL
        self.errorLog = errorLog
        self.logMaximumBytes = logMaximumBytes
        self.providers = providers
        self.permissions = permissions
        self.workingDirectory = workingDirectory
        self.policyDirectory = policyDirectory
        self.packageDirectory = packageDirectory
        self.packages = packages
        self.services = services
        self.schedules = schedules
        self.interceptors = interceptors
        self.pool = pool
        self.session = session
        self.skipped = skipped
    }
    
    // MARK: - Public
    /// What an invoke takes of these settings.
    func invokeConfiguration(hooks: BackendHookRelay) throws -> InvokeConfiguration {
        var backends: [String: any Backend] = [:]
        var configurations: [String: BackendConfiguration] = [:]
        
        for provider in providers {
            backends[provider.name] = BackendFactory.make(provider.backend, permissions: permissions, hooks: hooks)
            configurations[provider.name] = provider.backend
        }
        
        return InvokeConfiguration(
            backends: BackendRegistry(backends),
            configurations: configurations,
            defaultModel: session.defaultModel,
            compaction: CompactionSettings(
                contextLimit: session.contextLimit,
                coldCompactFloor: session.coldCompactFloor,
                summary: try session.summaryCompaction()
            )
        )
    }
    
    static func cwdDefault() -> ForgeConfig {
        let cwd = URL(
            fileURLWithPath: FileManager.default.currentDirectoryPath,
            isDirectory: true
        )
        
        return ForgeConfig(
            stateDirectory: cwd,
            logJSONL: cwd.appendingPathComponent("forge.log.jsonl"),
            errorLog: cwd.appendingPathComponent("error.log"),
            providers: [
                ProviderConfig(name: "claude", backend: .claude(executable: "claude"))
            ]
        )
    }
    
    // MARK: - Private
}
