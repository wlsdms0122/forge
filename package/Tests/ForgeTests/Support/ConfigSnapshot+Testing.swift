//
//  ConfigSnapshot+Testing.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge

extension ConfigSnapshot {
    /// A configuration no invoke opens a session with.
    init(_ report: ConfigReport) {
        self.init(
            report,
            invoke: InvokeConfiguration(backends: BackendRegistry([:]), compaction: CompactionSettings())
        )
    }
}
