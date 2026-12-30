//
//  DaemonReloadMethod.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

actor DaemonReloadMethod {
    // MARK: - Property
    private let configPath: String?
    private let instanceHome: URL
    private let packages: PackageSet
    private let hooks: BackendHookRelay
    private let configSnapshot: ConfigSnapshot
    private let pool: WorkflowPool
    private let supervisor: ServiceSupervisor
    /// Puts the schedules that are written in force, and answers the ids of
    /// those that changed.
    private let declareSchedules: @Sendable (DeclaredSchedules) async -> [String]
    /// The reload that came last; the next one starts once it is over.
    private var last: Task<JSONValue, any Error>?
    
    // MARK: - Initializer
    init(
        configPath: String?,
        instanceHome: URL,
        packages: PackageSet,
        hooks: BackendHookRelay,
        configSnapshot: ConfigSnapshot,
        pool: WorkflowPool,
        supervisor: ServiceSupervisor,
        declareSchedules: @escaping @Sendable (DeclaredSchedules) async -> [String]
    ) {
        self.configPath = configPath
        self.instanceHome = instanceHome
        self.packages = packages
        self.hooks = hooks
        self.configSnapshot = configSnapshot
        self.pool = pool
        self.supervisor = supervisor
        self.declareSchedules = declareSchedules
    }
    
    // MARK: - Public
    /// A task of its own, so a caller that goes away leaves no reload half done.
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        try ServiceAuthorization.requireGlobal(claims: claims, method: "daemon.reload")
        
        let previous = last
        let reload = Task {
            _ = await previous?.result
            
            return try await self.reload()
        }
        
        last = reload
        
        return try await reload.value
    }
    
    // MARK: - Private
    /// Everything that can refuse the file comes before the first change.
    private func reload() async throws -> JSONValue {
        let (config, report) = try ConfigLoader.loadResolved(
            configPath: configPath,
            instanceHome: instanceHome,
            inForce: packages
        )
        let invoke = try config.invokeConfiguration(hooks: hooks)
        
        let change = await configSnapshot.replace(with: report, invoke: invoke)
        
        await pool.resize(
            maximumConcurrentSteps: config.pool.maximumConcurrentSteps,
            maximumActiveRuns: config.pool.maximumActiveRuns
        )
        
        let services = await supervisor.reload(config.services)
        
        let schedules = await declareSchedules(config.schedules)
        
        // The report prints a part of the settings of a service and a schedule.
        let changed = (services["changed"] ?? []).map { name in "service.\(name)" }
            + schedules.map { id in "schedule.\(id)" }
        let applied = Set(change.applied).union(changed).sorted()
        
        return [
            "applied": .array(applied.map(JSONValue.string)),
            "restart": .array(change.restart.map(JSONValue.string)),
            "skipped": .array(config.skipped.map(\.fields)),
            "services": .object(services.mapValues { names in .array(names.map(JSONValue.string)) })
        ]
    }
}
