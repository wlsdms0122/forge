//
//  ScheduleCreateMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ScheduleCreateMethod: Sendable {
    // MARK: - Property
    let store: ScheduleStore
    let ledger: FireLedger
    let workflows: WorkflowReader
    let policyStore: PolicyStore
    let workRegistry: WorkRegistry

    // MARK: - Initializer
    init(
        store: ScheduleStore,
        ledger: FireLedger,
        workflows: WorkflowReader,
        policyStore: PolicyStore,
        workRegistry: WorkRegistry
    ) {
        self.store = store
        self.ledger = ledger
        self.workflows = workflows
        self.policyStore = policyStore
        self.workRegistry = workRegistry
    }

    // MARK: - Public
    // The trigger the request gives, read by `Trigger`'s rules; `after` is a
    // fire time relative to now, and a `once` must lie ahead of now.
    static func parseTrigger(_ request: RPCObject, now: Date = Date()) throws -> Trigger {
        let fields = Trigger.CodingKeys.allCases.reduce(into: [String: JSONValue]()) { fields, key in
            guard let value = request[key.stringValue], value.stringValue != "" else { return }
            
            fields[key.stringValue] = value
        }
        
        if let after = try request.text("after") {
            guard fields.isEmpty else {
                throw ProtocolError(
                    "schedule.create: 'after' is a fire time relative to now and takes no"
                        + " 'once', 'every', 'at', 'days' or 'timezone'"
                )
            }
            
            let seconds: Int
            
            do {
                seconds = try Interval.parse(after)
            } catch {
                throw ProtocolError(
                    "schedule.create: 'after' must be a duration like 30s / 5m / 1h / 2d (compound 1h30m): '\(after)'")
            }
            
            let fireAt = now.addingTimeInterval(Double(seconds))
            
            guard fireAt <= Trigger.lastMoment else {
                throw ProtocolError("schedule.create: 'after' reaches past the year 9999: '\(after)'")
            }
            
            return .once(fireAt: fireAt, timezone: .utc)
        }
        
        let trigger: Trigger
        
        do {
            trigger = try Trigger(reading: fields, now: now)
        } catch {
            throw ProtocolError("schedule.create: \(error.message)")
        }
        
        if case let .once(fireAt, timezone) = trigger, fireAt <= now {
            throw ProtocolError(
                "schedule.create: fire time must be in the future (\(Trigger.formatWallClock(fireAt, timezone: timezone)) \(timezone.name))")
        }
        
        return trigger
    }

    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        _ = try await workRegistry.requireLiveRecord(runID: claims.runID, context: "schedule.create")
        
        let (workflowName, specJSON) = try await Self.resolveDispatchTarget(
            fields: request.fields,
            context: "schedule.create",
            workflows: workflows
        )

        try await DispatchAuthorization.requireDispatch(
            claims: claims,
            workflow: workflowName,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: "schedule.create"
        )

        let now = Date()
        let trigger = try Self.parseTrigger(request.fields, now: now)
        let concurrency: ConcurrencyPolicy

        if let raw = try request.fields.string("concurrency") {
            guard let policy = ConcurrencyPolicy(rawValue: raw) else {
                throw ProtocolError("schedule.create: concurrency must be one of queue|skip|replace — '\(raw)'")
            }

            concurrency = policy
        } else {
            concurrency = .queue
        }

        let inputs = try request.fields.object("inputs")

        let scheduleID: String

        if let given = try request.fields.text("id") {
            scheduleID = given
        } else {
            scheduleID = "s-\(Int(Date().timeIntervalSince1970))-"
                + UUID().uuidString.prefix(6).lowercased()
        }

        let requested = Schedule(
            id: scheduleID,
            workflow: workflowName,
            trigger: trigger,
            concurrency: concurrency,
            inputs: inputs,
            spec: specJSON,
            maker: claims.principal
        )
        
        // What is left there of another that had the id is none of this one's.
        try await store.requireFree(requested.id)
        try await ledger.clear(requested.key)
        try await store.create(requested, at: now)

        var out: [String: JSONValue] = [
            "id":       .string(requested.id),
            "workflow": .string(workflowName),
            "trigger":  try JSONValue(encoding: trigger)
        ]

        if let at = trigger.onlySlot {
            out["fire_at"] = .string(ISO8601.string(at))
        }

        return .object(out)
    }

    // MARK: - Private
    private static func resolveDispatchTarget(
        fields: RPCObject,
        context: String,
        workflows: WorkflowReader
    ) async throws -> (name: String, spec: [String: JSONValue]?) {
        let nameParam = try fields.text("workflow")
        let specParam = try fields.object("spec")

        switch (nameParam, specParam) {
        case let (name?, nil):
            _ = try await workflows.workflow(at: name)

            return (name, nil)

        case let (nil, spec?):
            _ = try await workflows.inline(spec)

            return (Workflow.inlineSigil, spec)

        case (.some, .some):
            throw ProtocolError(
                "\(context): 'workflow' and 'spec' are mutually exclusive; pass only one")

        case (nil, nil):
            throw ProtocolError(
                "\(context): one of 'workflow' (its path) or 'spec' (inline workflow JSON) is required")
        }
    }
}
