//
//  CodexAttachmentTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("Codex attachment Tests")
struct CodexAttachmentTests {
    // MARK: - Property
    private static let attachments = [
        Forge.Attachment(path: "shot/a", data: AttachmentSample.png),
        Forge.Attachment(path: "shot/b", data: AttachmentSample.tiff)
    ]
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a turn hands codex a file of each attachment, which this user alone can read and which is gone after it")
    func attachmentsAreFilesOfTheTurn() async throws {
        // Given
        let codex = try FakeCodex()
        defer { codex.remove() }
        let sut = CodexBackend(executable: codex.executable.path)
        
        // When
        _ = try await sut.invoke(Self.invocation())
        
        // Then
        let call = try #require(try codex.calls().first)
        let images = try codex.images(of: 1)
        let paths = Self.images(in: call.arguments)
        
        #expect(call.prompt == "go")
        #expect(images.map(\.data) == Self.attachments.map(\.data))
        #expect(images.map(\.modes) == [["700", "600"], ["700", "600"]])
        #expect(paths.map { path in URL(fileURLWithPath: path).lastPathComponent } == ["1.png", "2.tiff"])
        #expect(paths.allSatisfy(Self.isGone))
    }
    
    @Test("the images stand between the command and the options, so no other word is taken for one", arguments: [
        (nil, ["exec"]),
        ("thread-1", ["exec", "resume"])
    ])
    func imagesStandBeforeTheOptions(thread: String?, command: [String]) {
        // Given
        
        // When
        let sut = CodexBackend.arguments(agentArguments: ["-c", "x=1"], images: ["/a", "/b"], resume: thread)
        
        // Then
        #expect(Array(sut.prefix(command.count + 5)) == command + ["--image", "/a", "--image", "/b", "--json"])
        #expect(sut.last == "-")
    }
    
    @Test("the files of a turn that fails are gone too")
    func filesOfAFailedTurnAreGone() async throws {
        // Given
        let codex = try FakeCodex()
        defer { codex.remove() }
        try codex.lose("thread-9")
        let sut = CodexBackend(executable: codex.executable.path)
        
        // When
        await #expect(throws: BackendSessionLost.self) {
            _ = try await sut.invoke(Self.invocation(session: CodexSession(threadIdentifier: "thread-9", turnIndex: 1)))
        }
        
        // Then
        let paths = Self.images(in: try #require(try codex.calls().first).arguments)
        
        #expect(paths.count == 2)
        #expect(paths.allSatisfy(Self.isGone))
    }
    
    @Test("the files of a turn that is cancelled stand while codex runs and are gone after it")
    func filesOfACancelledTurnAreGone() async throws {
        // Given
        let codex = try FakeCodex(holdsTurns: true)
        defer { codex.remove() }
        let sut = CodexBackend(executable: codex.executable.path)
        let invocation = try Self.invocation()
        let turn = Task { try await sut.invoke(invocation) }
        let paths = Self.images(in: try await codex.heldTurn().arguments)
        let stood = !paths.contains(where: Self.isGone)
        
        // When
        turn.cancel()
        
        // Then
        await #expect(throws: CancellationError.self) { _ = try await turn.value }
        #expect(paths.count == 2)
        #expect(stood)
        #expect(paths.allSatisfy(Self.isGone))
    }
    
    @Test("a turn of a tool handler is handed its images, and the question of the hooks is not")
    func questionOfTheHooksIsHandedNoImage() async throws {
        // Given
        let codex = try FakeCodex()
        defer { codex.remove() }
        let sut = CodexBackend(
            executable: codex.executable.path,
            hooks: BackendHookRelay(executable: "/bin/forge")
        )
        
        // When
        _ = try await sut.invoke(Self.invocation(observer: StubToolCallObserver()))
        
        // Then
        let questions = try codex.questions()
        
        #expect(try codex.images(of: 1).count == 2)
        #expect(!questions.isEmpty)
        #expect(questions.allSatisfy { question in !question.contains("--image") })
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func invocation(
        session: CodexSession? = nil,
        observer: StubToolCallObserver? = nil
    ) throws -> AgentInvocation {
        AgentInvocation(
            id: "t",
            agent: try Agent(model: "codex"),
            prompt: "go",
            attachments: attachments,
            session: session,
            toolCalls: observer
        )
    }
    
    private static func images(in arguments: [String]) -> [String] {
        zip(arguments, arguments.dropFirst()).filter { option, _ in option == "--image" }.map { _, path in path }
    }
    
    private static func isGone(_ path: String) -> Bool {
        !FileManager.default.fileExists(atPath: URL(fileURLWithPath: path).deletingLastPathComponent().path)
    }
}
