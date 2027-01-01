//
//  Server.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

package actor Server {
    // MARK: - Property
    let config: ForgeConfig
    let bootedAt: Date
    let workflows: WorkflowReader
    let scheduleStore: ScheduleStore
    let fireLedger: FireLedger
    let policyStore: PolicyStore
    let workflowEventBus: WorkflowEventBus
    let workflowLogger: WorkflowLogger
    let workflowPool: WorkflowPool
    let workflowRunner: WorkflowRunner
    let workflowScheduler: WorkflowScheduler
    let sessionSweeper: SessionSweeper
    let providerStatusStore: ProviderStatusStore
    let serviceBus: ServiceBus
    let workRegistry: WorkRegistry
    let serviceSupervisor: ServiceSupervisor
    let tokenAuthority: TokenAuthority
    let router: RPCRouter
    let instanceHome: URL
    let socketPath: String
    let instance: String
    
    private let configSnapshot: ConfigSnapshot
    private let socketServer: UnixSocketServer
    private let acceptLoop: AcceptLoop
    private var instanceLock: FileLock?
    private var stopped = false
    
    // MARK: - Initializer
    init(
        config: ForgeConfig,
        configReport: ConfigReport,
        instanceHome: URL,
        instance: String,
        configPath: String? = nil,
        vocabulary: ForgeVocabulary
    ) throws {
        let hookRelay = BackendHookRelay()
        let invokeConfiguration = try config.invokeConfiguration(hooks: hookRelay)
        let configSnapshot = ConfigSnapshot(configReport, invoke: invokeConfiguration)
        let providerStatusStore = ProviderStatusStore(
            providers: config.providers,
            backends: invokeConfiguration.backends
        )
        
        self.config = config
        self.configSnapshot = configSnapshot
        self.providerStatusStore = providerStatusStore
        self.instanceHome = instanceHome
        self.socketPath = Instance.socket(in: instanceHome)
        self.instance = instance
        self.bootedAt = Date()
        
        var preInterceptors: [any PreInterceptor] = []
        var postInterceptors: [any PostInterceptor] = []
        var errorInterceptors: [any ErrorInterceptor] = []
        
        let logging = LoggingInterceptor()
        
        if config.interceptors.logging { preInterceptors.append(logging) }
        if config.interceptors.logging { postInterceptors.append(logging) }
        if config.interceptors.logging { errorInterceptors.append(logging) }
        
        let executor = AgentExecutor(
            preInterceptors: preInterceptors,
            postInterceptors: postInterceptors,
            errorInterceptors: errorInterceptors
        )
        let scheduleStore = ScheduleStore(
            directory: config.stateDirectory.appendingPathComponent("schedule"),
            standingFile: config.stateDirectory.appendingPathComponent("schedule-standing.json")
        )
        let fireLedger = FireLedger(
            path: config.stateDirectory.appendingPathComponent("fire-ledger.json")
        )
        let sessionStore = SessionStore(
            directory: config.stateDirectory.appendingPathComponent("sessions", isDirectory: true)
        )
        let workingDirectory = WorkingDirectory(directory: config.workingDirectory, packages: config.packages)
        let workflowsLocal = WorkflowReader(
            workingDirectory: workingDirectory,
            builder: WorkflowBuilder(vocabulary: vocabulary)
        )
        let policyStoreLocal = PolicyStore(directory: config.policyDirectory)
        let bus = WorkflowEventBus()
        let serviceBus = ServiceBus()
        let workRegistryLocal = WorkRegistry()
        let tokenAuthorityLocal = TokenAuthority()
        let supervisorLocal = ServiceSupervisor(
            services: config.services,
            directory: config.stateDirectory.appendingPathComponent("services", isDirectory: true),
            tokenAuthority: tokenAuthorityLocal,
            lastRegistered: { name in await serviceBus.lastRegistered(name) }
        )
        let messenger = ServiceMessenger(
            serviceBus: serviceBus,
            supervisor: supervisorLocal,
            workRegistry: workRegistryLocal
        )
        self.tokenAuthority = tokenAuthorityLocal
        self.serviceSupervisor = supervisorLocal
        
        let workflowLoggerLocal = WorkflowLogger(bus: bus)
        let pool = WorkflowPool(
            maximumConcurrentSteps: config.pool.maximumConcurrentSteps,
            maximumActiveRuns: config.pool.maximumActiveRuns
        )
        let runnerLocal = WorkflowRunner(
            workflows: workflowsLocal,
            eventBus: bus,
            policyStore: policyStoreLocal,
            pool: pool,
            workRegistry: workRegistryLocal,
            tokenAuthority: tokenAuthorityLocal,
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(
                    executor: executor,
                    sessions: sessionStore,
                    providerStatus: providerStatusStore,
                    configuration: { await configSnapshot.invoke }
                ),
                resources: ResourceReader(workingDirectory: workingDirectory),
                services: messenger,
                isolation: AgentSessionIsolation()
            )
        )
        let scheduler = WorkflowScheduler(
            workflows: workflowsLocal,
            store: scheduleStore,
            ledger: fireLedger,
            runner: runnerLocal
        )
        
        self.workflows = workflowsLocal
        self.scheduleStore = scheduleStore
        self.fireLedger = fireLedger
        self.policyStore = policyStoreLocal
        self.workflowEventBus = bus
        self.workflowLogger = workflowLoggerLocal
        self.workflowPool = pool
        self.workflowRunner = runnerLocal
        self.workflowScheduler = scheduler
        self.sessionSweeper = SessionSweeper(
            store: sessionStore,
            retention: .seconds(config.session.retentionDays * 24 * 3600)
        )
        self.serviceBus = serviceBus
        self.workRegistry = workRegistryLocal
        
        let daemonStatusMethod = DaemonStatusMethod(
            instance: instance,
            socketPath: socketPath,
            stateDirectory: config.stateDirectory,
            bootedAt: self.bootedAt,
            configSnapshot: configSnapshot,
            scheduleStore: scheduleStore,
            policyStore: policyStoreLocal,
            supervisor: supervisorLocal,
            serviceBus: serviceBus
        )
        let workflow = WorkflowNamespace(
            runner: runnerLocal,
            workflows: workflowsLocal,
            workRegistry: workRegistryLocal,
            pool: pool,
            policyStore: policyStoreLocal,
            eventBus: bus
        )
        let schedule = ScheduleNamespace(
            scheduler: scheduler,
            policyStore: policyStoreLocal,
            workRegistry: workRegistryLocal
        )
        let session = SessionNamespace(store: sessionStore)
        let provider = ProviderNamespace(store: providerStatusStore)
        let hook = HookNamespace(relay: hookRelay)
        let resource = ResourceNamespace(workingDirectory: workingDirectory)
        let policy = PolicyNamespace(store: policyStoreLocal)
        let token = TokenNamespace(authority: tokenAuthorityLocal)
        let daemon = DaemonNamespace(
            status: daemonStatusMethod,
            reload: DaemonReloadMethod(
                configPath: configPath,
                instanceHome: instanceHome,
                packages: config.packages,
                hooks: hookRelay,
                configSnapshot: configSnapshot,
                pool: pool,
                supervisor: supervisorLocal,
                reloadSchedules: { declared in await scheduler.reload(with: declared) },
                reloadProviders: { providers, backends in
                    await providerStatusStore.reconcile(with: providers, backends: backends)
                }
            )
        )
        let service = ServiceNamespace(
            supervisor: supervisorLocal,
            serviceBus: serviceBus,
            messenger: messenger
        )
        let router = RPCRouter(
            methods: workflow.methods
                + schedule.methods
                + session.methods
                + provider.methods
                + hook.methods
                + resource.methods
                + policy.methods
                + token.methods
                + daemon.methods
                + service.methods,
            authority: tokenAuthorityLocal
        )
        
        self.router = router
        self.socketServer = UnixSocketServer(path: socketPath)
        self.acceptLoop = AcceptLoop(server: socketServer, router: router)
    }
    
    // MARK: - Public
    func boot() async throws {
        try Instance.checkSocketLength(socketPath)
        
        // Held from before anything of the instance is read until the daemon
        // is gone, so of two started together one does nothing at all.
        try FileManager.default.createDirectory(at: instanceHome, withIntermediateDirectories: true)
        instanceLock = try FileLock(at: Instance.lock(in: instanceHome))
        
        guard instanceLock != nil, !UnixSocketServer.isLive(path: socketPath) else {
            throw SocketError("daemon already running at \(socketPath): "
                + "stop it, or use a different --instance")
        }
        
        setenv("FORGE_SOCKET", socketPath, 1)
        setenv("FORGE_STATE", config.stateDirectory.path, 1)
        unsetenv(BackendHookRelay.environmentVariable)
        
        await Log.shared.setSink(config.logJSONL)
        await Log.shared.setErrorSink(config.errorLog)
        await Log.shared.setMaxBytes(config.logMaximumBytes)
        await scheduleStore.ensureDirectory()
        await workflowScheduler.reload(with: config.schedules)
        await policyStore.reload()
        await workflowLogger.start()
        await workflowScheduler.start()
        await sessionSweeper.start()
        
        try await acceptLoop.start()
        
        writeBootstrapToken()
        
        await serviceSupervisor.boot()
        
        writeRuntimeInfo()
        
        await Log.shared.append(
            "runtime.boot",
            [
                "state_directory":            config.stateDirectory.path,
                "socket":                     socketPath,
                "working_directory":          config.workingDirectory?.path ?? "",
                "schedule_directory":         scheduleStore.directory.path,
                "policy_directory":           config.policyDirectory?.path ?? ""
            ],
            level: .default,
            category: "runtime"
        )
    }
    
    func stop() async {
        guard !stopped else { return }
        
        stopped = true
        
        await Log.shared.append(
            "runtime.stop",
            [:],
            level: .default,
            category: "runtime"
        )
        await workflowPool.beginShutdown()
        await serviceSupervisor.beginShutdown()
        await workflowScheduler.stop()
        await sessionSweeper.stop()
        
        let leftover = await workflowPool.drain()
        
        if leftover.isEmpty {
            await workflowScheduler.drain()
        } else {
            FileHandle.standardError.write(Data(
                "forge: shutdown drain grace expired with \(leftover.count) run(s) still live: \(leftover.map(\.runID).joined(separator: ", "))\n".utf8))
        }
        
        // A run may wait on a service, and one the shutdown meets ends
        // cancelled, so the services go once the runs are over.
        await serviceSupervisor.stopAll()
        await workflowLogger.stop()
        await acceptLoop.stop()
        
        deleteRuntimeInfo()
        instanceLock = nil
    }
    
    package static func run(configPath: String?, instance: String?) async throws {
        let absoluteConfigPath = configPath
            .map { path in URL(fileURLWithPath: path).standardizedFileURL.path }
        let home = try Instance.home(instance: instance)
        let (configuration, report) = try ConfigLoader.loadResolved(
            configPath: absoluteConfigPath,
            instanceHome: home
        )
        
        for table in configuration.skipped { FileHandle.standardError.write(Data(table.warning.utf8)) }
        
        let server = try Server(
            config: configuration,
            configReport: report,
            instanceHome: home,
            instance: Instance.name(instance),
            configPath: absoluteConfigPath,
            vocabulary: ForgeVocabulary()
        )
        
        // A signal that comes during the boot stops the daemon once it is up.
        let stopSignal = AsyncSignalWaiter()
        
        try await server.boot()
        await stopSignal.wait()
        await server.stop()
    }
    
    // MARK: - Private
    /// Whoever starts the daemon and names a descriptor is written a token
    /// there. Nobody needs one to begin with: its own user asks without.
    private func writeBootstrapToken() {
        let named = ProcessInfo.processInfo.environment["FORGE_BOOTSTRAP_FD"]
        unsetenv("FORGE_BOOTSTRAP_FD")
        
        guard let descriptor = named.flatMap({ named in Int32(named) }), descriptor >= 0 else { return }
        
        let token = tokenAuthority.mint(TokenClaims(principal: Principal.administrator))
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        
        do {
            try handle.write(contentsOf: Data((token + "\n").utf8))
            try handle.close()
        } catch {
            FileHandle.standardError.write(Data(
                "forge: bootstrap token not written to descriptor \(descriptor): \(error)\n".utf8))
        }
    }
    
    private func runtimeInfoURL() -> URL {
        Instance.runtimeInfo(in: instanceHome)
    }
    
    private func writeRuntimeInfo() {
        let info: [String: Any] = [
            "socket":                     socketPath,
            "instance":                   instance,
            "version":                    Version.current,
            "pid":                        ProcessInfo.processInfo.processIdentifier,
            "started_at":                 ISO8601DateFormatter().string(from: bootedAt),
            "log_jsonl":                  config.logJSONL.path,
            "error_log":                  config.errorLog.path,
            "working_directory":          config.workingDirectory?.path ?? "",
            "schedule_directory":         scheduleStore.directory.path
        ]
        let url = runtimeInfoURL()
        
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        
        if let data = try? JSONSerialization.data(
            withJSONObject: info,
            options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        ) {
            try? data.write(to: url)
        }
    }
    
    private func deleteRuntimeInfo() {
        try? FileManager.default.removeItem(at: runtimeInfoURL())
    }
}
