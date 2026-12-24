//
//  JobNamespaceTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("JobNamespace Tests", .exclusive(.standardError))
struct JobNamespaceTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("jobnamespace")

    // MARK: - Initializer
    // MARK: - Test
    @Test(
        "A job that is not there is a ProtocolError, whichever method names it",
        arguments: ["job.show", "job.update", "job.delete"]
    )
    func aMissingJobIsAProtocolError(method: String) async throws {
        // Given
        let sut = JobStore(directory: try temporary.make("missing"))

        // When
        let error = await #expect(throws: ProtocolError.self) {
            try await call(method, ["id": "ghost", "note": "x"], on: sut)
        }

        // Then
        #expect(error?.message == "job not found: ghost")
    }

    @Test(
        "A job file that does not read is a JobStoreError, whichever method names it",
        arguments: ["job.show", "job.update", "job.delete"]
    )
    func anUnreadableJobIsAJobStoreError(method: String) async throws {
        // Given
        let directory = try temporary.make("unreadable")
        let file = directory.appendingPathComponent("torn.json")
        try "}{".write(to: file, atomically: true, encoding: .utf8)
        let sut = JobStore(directory: directory)

        // When
        let error = await #expect(throws: JobStoreError.self) {
            try await call(method, ["id": "torn", "note": "x"], on: sut)
        }

        // Then
        #expect(error?.message == "job file present but unreadable: torn")
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test("A new plan item needs a description, and one refused leaves the job as it was")
    func aNewPlanItemNeedsADescription() async throws {
        // Given
        let sut = JobStore(directory: try temporary.make("plan"))
        try await sut.create(Job(
            id: "j", title: "t", plan: try Job.Plan(entries: [.auto(desc: "first", status: nil)]),
            createdAt: "2026-12-24T00:00:00Z", updatedAt: "2026-12-24T00:00:00Z"))

        // When
        await #expect(throws: ProtocolError.self) {
            try await call("job.update", ["id": "j", "note": "x", "item": 3, "item_status": "done"], on: sut)
        }
        _ = try await call("job.update", ["id": "j", "item": 1, "item_status": "done"], on: sut)
        _ = try await call("job.update", ["id": "j", "item": 2, "item_desc": "second"], on: sut)

        // Then
        let job = try #require(await sut.lookup("j"))
        #expect(job.plan.items.map(\.desc) == ["first", "second"])
        #expect(job.plan.items.first?.status == "done")
        #expect(job.comments.isEmpty)
    }

    @Test("A list is newest first, filtered by status and by origin")
    func listFiltersAndSorts() async throws {
        // Given
        let sut = JobStore(directory: try temporary.make("list"))

        for (id, day, status) in [("old", "01", "todo"), ("new", "03", "todo"), ("done", "02", "done")] {
            try await sut.create(Job(
                id: id, title: id, status: status, origin: ["channel": .string("C-\(id)")],
                createdAt: "2026-12-01T00:00:00Z", updatedAt: "2026-12-\(day)T00:00:00Z"))
        }

        // When
        let all = try await call("job.list", [:], on: sut)
        let todo = try await call("job.list", ["status": "todo"], on: sut)
        let origin = try await call("job.list", ["origin_key": "channel", "origin_value": "C-done"], on: sut)

        // Then
        #expect(ids(all) == ["new", "done", "old"])
        #expect(ids(todo) == ["new", "old"])
        #expect(ids(origin) == ["done"])
        #expect(all["jobs"]?.arrayValue?.first?["open"] == false)
        #expect(all["jobs"]?.arrayValue?.first?["updated_at"] == "2026-12-03T00:00:00Z")
    }

    // MARK: - Public
    // MARK: - Private
    private func ids(_ result: JSONValue) -> [JSONValue?]? {
        result["jobs"]?.arrayValue?.map { row in row["id"] }
    }

    private func call(_ name: String, _ params: [String: JSONValue], on store: JobStore) async throws -> JSONValue {
        let methods = JobNamespace(store: store, workRegistry: WorkRegistry()).methods

        guard case let .unary(_, handle)? = methods.first(where: { method in method.name == name })?.handler else {
            throw UnknownMethod("no unary method \(name)")
        }

        return try await handle(
            RPCRequest(id: "j", method: name, params: params),
            TokenClaims(principal: "system:admin", id: "tok")
        )
    }
}
