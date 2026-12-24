//
//  AgentService+Testing.swift
//  ForgeTests
//
//  Created by JSilver on 11/22/26.
//

@testable import Forge
import Foundation

extension AgentService {
    /// A live agent with one backend, registered under the provider `claude`.
    init(
        backend: any Backend,
        sessions: SessionStore? = nil,
        compaction: CompactionSettings = CompactionSettings()
    ) {
        self.init(backends: BackendRegistry(["claude": backend]), sessions: sessions, compaction: compaction)
    }
    
    /// Without `sessions` it is over a session directory of its own, for tests that keep no session.
    init(
        backends: BackendRegistry,
        sessions: SessionStore? = nil,
        compaction: CompactionSettings = CompactionSettings()
    ) {
        self.init(
            executor: AgentExecutor(),
            sessions: sessions ?? SessionStore(
                directory: FileManager.default.temporaryDirectory
                    .appendingPathComponent("forge-sessions-\(UUID().uuidString)", isDirectory: true)
            ),
            configuration: ConfigSnapshot(
                ConfigReport(tomlPath: nil, entries: []),
                invoke: InvokeConfiguration(backends: backends, compaction: compaction)
            )
        )
    }
}
