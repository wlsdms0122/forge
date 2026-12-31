//
//  DaemonStatusMethod.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct DaemonStatusMethod: Sendable {
    // MARK: - Property
    let instance: String
    let socketPath: String
    let stateDirectory: URL
    let bootedAt: Date
    let configSnapshot: ConfigSnapshot
    let scheduleStore: ScheduleStore
    let policyStore: PolicyStore
    let supervisor: ServiceSupervisor
    let serviceBus: ServiceBus
    
    // MARK: - Initializer
    // MARK: - Public
    func handle(_ request: RPCRequest) async throws -> JSONValue {
        let report = await configSnapshot.report
        var config = report.fields
        
        if var values = config["values"]?.arrayValue {
            values.append(["key": "socket", "value": .string(socketPath), "source": "instance"])
            values.append(["key": "state_directory", "value": .string(stateDirectory.path), "source": "instance"])
            config["values"] = .array(values)
        }
        
        let schedules = await scheduleStore.snapshot()
        let policy = await policyStore.reload()
        let isStopping = await supervisor.isStopping
        let isUp = await supervisor.isUp
        let services = await supervisor.statuses()
        let registered = Set(await serviceBus.listing().map(\.0))
        
        let daemon: JSONValue = [
            "instance": .string(instance),
            "version": .string(Version.current),
            "socket": .string(socketPath),
            "pid": .int(Int(ProcessInfo.processInfo.processIdentifier)),
            "started_at": .string(ISO8601.string(bootedAt)),
            "uptime_s": .int(Int(Date().timeIntervalSince(bootedAt)))
        ]
        
        let runtime: JSONValue = [
            "schedules": [
                "total": .int(schedules.entries.count),
                "enabled": .int(schedules.entries.filter(\.standing.isEnabled).count)
            ],
            "services": .array(services.map { record in
                var object = record.fields
                object["registered"] = .bool(registered.contains(record.name))
                
                return .object(object)
            })
        ]
        
        var reasons = report.skipped.map(\.fields)
        reasons += services.compactMap { record in
            record.shortfall.map { shortfall in
                .object(shortfall.merging(["table": .string("service.\(record.name)")]) { _, table in table })
            }
        }
        reasons += schedules.unusable.map { failure in
            ["schedule": .string(failure.path), "reason": .string(failure.reason)]
        }
        reasons += policy.failures.map { failure in
            ["policy": .string(failure.path), "reason": .string(failure.reason)]
        }
        
        let state: DaemonState
        
        if isStopping {
            state = .stopping
        } else if !isUp || !services.allSatisfy(\.isSettled) {
            state = .starting
        } else {
            state = reasons.isEmpty ? .ready : .degraded
        }
        
        return [
            "state": .string(state.rawValue),
            "reasons": .array(reasons),
            "daemon": daemon,
            "config": .object(config),
            "runtime": runtime
        ]
    }
    
    // MARK: - Private
}
