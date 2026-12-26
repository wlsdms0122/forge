//
//  JobCreateMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation



struct JobCreateMethod: Sendable {
    // MARK: - Property
    let store: JobStore

    // MARK: - Initializer
    init(store: JobStore) {
        self.store = store
    }

    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        let title = try request.fields.requiredText("title")

        let now = ISO8601.preciseString(Date())

        let fields = request.fields
        let origin = try fields.object("origin")
        let brief = try fields.string("brief") ?? ""
        let refs = try refs(of: fields)
        let planEntries = try planEntries(of: fields)
        let plan: Job.Plan

        do {
            plan = try Job.Plan(entries: planEntries)
        } catch let error as Job.Plan.DuplicateID {
            throw ProtocolError("job.create: \(error.message)")
        }

        let parentJob: String?

        if let parent = try fields.text("parent_job") {
            guard let job = await store.lookup(parent) else {
                throw ProtocolError("job.create: parent job not found: '\(parent)'")
            }

            parentJob = job.id
        } else {
            parentJob = nil
        }

        let status = try fields.text("status")

        let id: String

        if let given = try fields.text("id") {
            id = given
        } else {
            id = "j-" + UUID().uuidString.prefix(8).lowercased()
        }

        let job = Job(
            id: id,
            title: title,
            status: status,
            origin: origin,
            parentJob: parentJob,
            brief: brief,
            refs: refs,
            plan: plan,
            createdBy: claims.id,
            updatedBy: claims.id,
            createdAt: now,
            updatedAt: now
        )

        try await store.create(job)

        if let parentJob {
            await store.addChild(
                parentID: parentJob,
                childID: id,
                by: claims.id,
                note: "spawned \(id): \(title)"
            )
        }

        var result: [String: JSONValue] = ["id": .string(id), "title": .string(title)]

        if let status { result["status"] = .string(status) }

        return .object(result)
    }

    // MARK: - Private
    // A text stands for a reference without a note.
    private func refs(of fields: RPCObject) throws -> [Job.Ref] {
        guard fields["refs"] != nil else { return [] }

        guard let items = try? fields.array("refs") else {
            throw ProtocolError("job.create: 'refs' must be a JSON array of {ref,note?} objects or strings")
        }

        return try items.enumerated().map { index, item in
            let values = item.objectValue ?? ["ref": item]
            let reference = RPCObject(values, context: "job.create: refs[\(index)]")

            guard let ref = try? reference.text("ref") else {
                throw ProtocolError("job.create: refs[\(index)] needs 'ref' (string) — shape: {\"ref\":\"...\",\"note\"?:\"...\"} or a plain string")
            }

            return Job.Ref(ref: ref, note: try reference.string("note"))
        }
    }

    // A text stands for an item without a status.
    private func planEntries(of fields: RPCObject) throws -> [Job.Plan.Entry] {
        guard fields["plan"] != nil else { return [] }

        guard let items = try? fields.array("plan") else {
            throw ProtocolError("job.create: 'plan' must be a JSON array of {id?,desc,status?} objects or strings")
        }

        return try items.enumerated().map { index, item in
            guard item.stringValue != nil || item.objectValue != nil else {
                throw ProtocolError("job.create: plan[\(index)] must be {\"id\"?:int,\"desc\":\"...\",\"status\"?:\"...\"} or a plain string")
            }

            let entry = RPCObject(item.objectValue ?? ["desc": item], context: "job.create: plan[\(index)]")

            guard let desc = try? entry.text("desc") else {
                throw ProtocolError("job.create: plan[\(index)] needs 'desc' (string)")
            }

            let status = try entry.string("status")

            guard entry["id"] != nil else { return .auto(desc: desc, status: status) }

            guard let id = try? entry.integer("id") else {
                throw ProtocolError("job.create: plan[\(index)].id must be an integer — omit it to auto-number")
            }
            guard id >= 1 else {
                throw ProtocolError("job.create: plan[\(index)].id must be 1 or more: \(id)")
            }

            return .explicit(Job.PlanItem(id: id, desc: desc, status: status))
        }
    }
}
