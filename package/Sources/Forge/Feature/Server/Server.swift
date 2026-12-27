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
    let jobStore: JobStore
    let jobDirectory: URL
    let policyStore: PolicyStore
    let workflowEventBus: WorkflowEventBus
    let workflowLogger: WorkflowLogger
    let workflowPool: WorkflowPool
    let workflowRunner: WorkflowRunner
    let workflowScheduler: WorkflowScheduler
    let sessionSweeper: SessionSweeper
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
        let configSnapshot = ConfigSnapshot(configReport, invoke: try config.invokeConfiguration(hooks: hookRelay))
        
        self.config = config
        self.configSnapshot = configSnapshot
        self.instanceHome = instanceHome
        self.socketPath = Instance.socket(in: instanceHome)
        self.instance = instance
        self.bootedAt = Date()
        
        let jobDirectoryLocal = config.stateDirectory.appendingPathComponent("jobs")
        let jobStoreLocal = JobStore(directory: jobDirectoryLocal)
        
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
            enabledFile: config.stateDirectory.appendingPathComponent("schedule-enabled.json")
        )
        let fireLedger = FireLedger(
            path: config.stateDirectory.appendingPathComponent("fire-ledger.json")
        )
        let sessionStore = SessionStore(
            directory: config.stateDirectory.appendingPathComponent("sessions", isDirectory: true)
        )
        let workingDirectory = WorkingDirectory(directory: config.workingDirectory)
        let workflowsLocal = WorkflowReader(
            workingDirectory: workingDirectory,
            builder: WorkflowBuilder(vocabulary: vocabulary)
        )
        let policyStoreLocal = PolicyStore(directory: config.policyDirectory)
        let bus = WorkflowEventBus()
        let serviceBus = ServiceBus()
        let workRegistryLocal = WorkRegistry()
        let messenger = ServiceMessenger(serviceBus: serviceBus, workRegistry: workRegistryLocal)
        let tokenAuthorityLocal = TokenAuthority()
        self.tokenAuthority = tokenAuthorityLocal
        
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
            jobStore: jobStoreLocal,
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(
                    executor: executor,
                    sessions: sessionStore,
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
        self.jobStore = jobStoreLocal
        self.jobDirectory = jobDirectoryLocal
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
        
        let supervisorLocal = ServiceSupervisor(
            services: config.services,
            directory: config.stateDirectory.appendingPathComponent("services", isDirectory: true),
            tokenAuthority: tokenAuthorityLocal
        )
        self.serviceSupervisor = supervisorLocal
        
        let daemonStatusMethod = DaemonStatusMethod(
            instance: instance,
            socketPath: socketPath,
            stateDirectory: config.stateDirectory,
            bootedAt: self.bootedAt,
            configSnapshot: configSnapshot,
            scheduleStore: scheduleStore,
            jobStore: jobStoreLocal,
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
            store: scheduleStore,
            ledger: fireLedger,
            workflows: workflowsLocal,
            policyStore: policyStoreLocal,
            workRegistry: workRegistryLocal
        )
        let job = JobNamespace(store: jobStoreLocal, workRegistry: workRegistryLocal)
        let session = SessionNamespace(store: sessionStore)
        let hook = HookNamespace(relay: hookRelay)
        let resource = ResourceNamespace(workingDirectory: workingDirectory)
        let policy = PolicyNamespace(store: policyStoreLocal)
        let token = TokenNamespace(authority: tokenAuthorityLocal)
        let daemon = DaemonNamespace(
            status: daemonStatusMethod,
            reload: DaemonReloadMethod(
                configPath: configPath,
                instanceHome: instanceHome,
                hooks: hookRelay,
                configSnapshot: configSnapshot,
                pool: pool,
                supervisor: supervisorLocal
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
                + job.methods
                + session.methods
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
        
        await Log.shared.setSink(config.logJSONL)
        await Log.shared.setErrorSink(config.errorLog)
        await Log.shared.setMaxBytes(config.logMaximumBytes)
        await scheduleStore.ensureDirectory()
        await scheduleStore.reload()
        await jobStore.reload()
        await jobStore.closeOrphans()
        await policyStore.reload()
        await workflowLogger.start()
        await workflowScheduler.start()
        await sessionSweeper.start()
        
        try await acceptLoop.start()
        
        emitBootstrapToken()
        
        await serviceSupervisor.boot()
        
        writeRuntimeInfo()
        
        await Log.shared.append(
            "runtime.boot",
            [
                "state_directory":            config.stateDirectory.path,
                "socket":                     socketPath,
                "working_directory":          config.workingDirectory?.path ?? "",
                "schedule_directory":         scheduleStore.directory.path,
                "job_directory":              jobDirectory.path,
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
        
        if !leftover.isEmpty {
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
    
    nonisolated static func bootstrapSink(descriptor: String?, isTTY: Bool) -> BootstrapSink {
        if let descriptor, let number = Int32(descriptor), number >= 0 { return .fd(number) }
        
        return isTTY ? .stdout : .withheld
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
    private func emitBootstrapToken() {
        let token = tokenAuthority.mint(TokenClaims(principal: "system:admin"))
        
        switch Self.bootstrapSink(
            descriptor: ProcessInfo.processInfo.environment["FORGE_BOOTSTRAP_FD"],
            isTTY: isatty(1) != 0
        ) {
        case let .fd(fd):
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
            do {
                try handle.write(contentsOf: Data((token + "\n").utf8))
                try handle.close()
            } catch {
                FileHandle.standardError.write(Data(
                    "forge: bootstrap token not written to descriptor \(fd): \(error)\n".utf8))
            }
            unsetenv("FORGE_BOOTSTRAP_FD")
        
        case .stdout:
            FileHandle.standardOutput.write(Data("forge: bootstrap-token \(token)\n".utf8))
        
        case .withheld:
            FileHandle.standardError.write(Data(
                ("forge: FORGE_BOOTSTRAP_FD unset and stdout is not a tty: bootstrap token withheld " +
                "(set FORGE_BOOTSTRAP_FD to receive it)\n").utf8))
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
            "schedule_directory":         scheduleStore.directory.path,
            "job_directory":              jobDirectory.path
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
