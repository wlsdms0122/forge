//
//  JobListMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct JobListMethod: Sendable {
    // MARK: - Property
    let store: JobStore

    // MARK: - Initializer
    init(store: JobStore) {
        self.store = store
    }

    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        let status = try request.fields.text("status")
        let originKey = try request.fields.text("origin_key")
        let originValue = try request.fields.string("origin_value")
        guard (originKey == nil) == (originValue == nil) else {
            throw ProtocolError("job.list: 'origin_key' and 'origin_value' are written together")
        }
        
        let snapshot = await store.snapshot()
        var jobs = snapshot.jobs

        if let status {
            jobs = jobs.filter { job in job.status == status }
        }

        if let originKey, let originValue {
            jobs = jobs.filter { job in
                guard let origin = job.origin?[originKey], case .string(let string) = origin else {
                    return false
                }

                return string == originValue
            }
        }

        let summary: [JSONValue] = jobs
            .map { job in
                var row: [String: JSONValue] = [
                    "id":         .string(job.id),
                    "title":      .string(job.title),
                    "updated_at": .string(job.updatedAt),
                    "open":       .bool(job.isOpen(excluding: claims.runID))
                ]

                if let status = job.status { row["status"] = .string(status) }

                if let last = job.events.last {
                    row["last_event"] = ["ts": .string(last.ts), "kind": .string(last.kind.rawValue)]
                }

                if let parent = job.parentJob { row["parent_job"] = .string(parent) }
                if !job.children.isEmpty { row["children"] = .array(job.children.map(JSONValue.string)) }
                if let origin = job.origin { row["origin"] = .object(origin) }

                return .object(row)
            }

        let failures: [JSONValue] = snapshot.failures.map { failure in
            [
                "path": .string(failure.path),
                "reason": .string(failure.reason),
                "mtime": .string(ISO8601.string(failure.mtime))
            ]
        }

        return ["jobs": .array(summary), "failures": .array(failures)]
    }

    // MARK: - Private
}
