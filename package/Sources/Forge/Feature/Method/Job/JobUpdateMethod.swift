//
//  JobUpdateMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct JobUpdateMethod: Sendable {
    // MARK: - Property
    let store: JobStore
    let workRegistry: WorkRegistry

    // MARK: - Initializer
    init(store: JobStore, workRegistry: WorkRegistry) {
        self.store = store
        self.workRegistry = workRegistry
    }

    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        let id = try request.fields.requiredText("id")

        let fields = request.fields
        let note = try fields.text("note")
        let brief = try fields.text("brief")
        let ref = try fields.text("ref")
        let refNote = try fields.text("ref_note")
        let item = try fields.integer("item")
        let itemDescription = try fields.string("item_desc")
        let itemStatus = try fields.text("item_status")
        let status = try fields.text("status")
        let by = claims.id
        let current = try await store.requireJob(id)

        if let item, itemDescription?.isEmpty ?? true,
            !current.plan.items.contains(where: { existing in existing.id == item }) {
            throw ProtocolError("job.update: plan item \(item) is new and needs an 'item_desc'")
        }

        await store.recordTouch(
            id: id,
            claims: claims,
            workRegistry: workRegistry,
            via: "job.update"
        )

        if let note {
            try await store.addComment(id: id, by: by, note: note)
        }

        if let brief {
            try await store.setBrief(id: id, by: by, brief)
        }

        if let ref {
            try await store.appendRef(id: id, by: by, ref: ref, note: refNote)
        }

        if let item {
            try await store.setPlanItem(id: id, by: by, item: item, desc: itemDescription, status: itemStatus)
        }

        if let status {
            try await store.setStatus(id: id, by: by, status)
        }

        let job = try await store.requireJob(id)

        var result: [String: JSONValue] = ["id": .string(job.id)]

        if let status = job.status { result["status"] = .string(status) }

        return .object(result)
    }

    // MARK: - Private
}
