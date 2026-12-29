//
//  SubprocessTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("Subprocess Tests")
struct SubprocessTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("child exit means completion, and background grandchildren are not waited on")
    func completesAtChildExitDespiteBackgroundGrandchild() async throws {
        // Given
        
        // When
        let startedAt = Date()
        let result = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", "sleep 30 & echo done"],
            cwd: nil, environment: nil)
        let elapsed = Date().timeIntervalSince(startedAt)
        
        // Then
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(result.stdout.contains("done"), "stdout: \(result.stdout)")
        #expect(elapsed < 15, "must complete at child exit, and was blocked \(elapsed)s by the grandchild's inherited pipe write-end")
    }
    
    @Test("when the child waits, the grandchild's output is captured too")
    func grandchildOutputCapturedWhenChildWaits() async throws {
        // Given
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", "{ sleep 0.3; echo late; } & wait"],
            cwd: nil, environment: nil)
        
        // Then
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(result.stdout.contains("late"), "stdout: \(result.stdout)")
    }
    
    @Test("grandchild output produced after the child exits is dropped")
    func grandchildOutputAfterChildExitIsDropped() async throws {
        // Given
        
        // When
        let startedAt = Date()
        let result = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", "{ sleep 30; echo late; } & echo early"],
            cwd: nil, environment: nil)
        let elapsed = Date().timeIntervalSince(startedAt)
        
        // Then
        #expect(result.stdout.contains("early"), "stdout: \(result.stdout)")
        #expect(!result.stdout.contains("late"), "post-child grandchild output was captured, a sign the completion anchor regressed to pipe-EOF")
        #expect(elapsed < 15)
    }
    
    @Test("a relative executable path resolves against cwd")
    func relativeExecutableResolvesAgainstCwd() async throws {
        // Given
        let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("forge-subproc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let script = temporaryDirectory.appendingPathComponent("hello.sh")
        try "#!/bin/sh\necho relative-ok\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: script.path)
        
        // When
        let result = try await Subprocess.run(
            executable: "./hello.sh", arguments: [], cwd: temporaryDirectory.path,
            environment: nil)
        
        // Then
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(result.stdout.contains("relative-ok"), "stdout: \(result.stdout)")
    }
    
    @Test("Hangul arguments are passed NFC-normalized")
    func argvIsNFCForKoreanText() async throws {
        // Given
        let nfcSong = "\u{C1A1}"
        
        #expect(nfcSong.utf8.count == 3, "the input itself is not NFC: escape sanity check")
        
        // When
        let result = try await Subprocess.run(
            executable: "/usr/bin/python3",
            arguments: ["-c",
                "import sys; print(','.join(format(b, '02x') for b in sys.argv[1].encode()))",
                nfcSong],
            cwd: nil, environment: nil)
        
        // Then
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        let output = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(output == "ec,86,a1", "expected NFC (ec 86 a1), got: \(output)")
    }
    
    @Test("a large non-ASCII argument passes without argument list too long")
    func largeNonASCIIArgumentSurvivesWithoutArgumentListTooLong() async throws {
        // Given
        let unit = "A non-ASCII text line: café naïve résumé content with spaces and a newline.\n"
        let big = String(repeating: unit, count: 6000)
        
        #expect(big.utf8.count > 250_000)
        
        // When
        let echoed = try await Subprocess.run(
            executable: "/bin/echo", arguments: ["-n", big], cwd: nil, environment: nil)
        
        // Then
        #expect(echoed.exitCode == 0, "stderr: \(echoed.stderr)")
        #expect(echoed.stdout == big, "a large non-ASCII argument must round-trip exactly (no word-splitting/inflation)")
    }
    
    @Test("stray non-UTF-8 bytes do not wipe the whole stream")
    func nonUTF8BytesDoNotWipeTheWholeStream() async throws {
        // Given
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", "printf '€€' | head -c 4"],
            cwd: nil, environment: nil)
        
        // Then
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("€"), "the valid prefix must be preserved: \(result.stdout.debugDescription)")
        #expect(result.stdout.contains("\u{FFFD}"), "broken bytes must surface as U+FFFD: \(result.stdout.debugDescription)")
        #expect(!result.stdout.isEmpty, "the whole stream must not silently vanish")
    }
    
    @Test("an absolute executable path is unaffected by cwd")
    func absoluteExecutableUnaffectedByCwd() async throws {
        // Given
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/echo", arguments: ["abs-ok"], cwd: "/tmp",
            environment: nil)
        
        // Then
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("abs-ok"), Comment(rawValue: result.stdout))
    }
    
    @Test("a subprocess has every variable of the daemon's environment")
    func daemonEnvironmentIsInheritedWhole() async throws {
        // Given
        let previous = ProcessInfo.processInfo.environment["PYTHONPATH"]
        setenv("PYTHONPATH", "/forge-probe", 1)
        defer {
            if let previous { setenv("PYTHONPATH", previous, 1) } else { unsetenv("PYTHONPATH") }
        }
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", "printf %s \"$PYTHONPATH\""], cwd: nil, environment: nil)
        
        // Then
        #expect(result.stdout == "/forge-probe")
    }
    
    @Test("the line callback fires immediately per line, with arrival time")
    func onStdoutLineEmitsPerLineWithArrivalTime() async throws {
        // Given
        let script = "echo line1; sleep 0.2; echo line2; sleep 0.2; echo line3"
        let collector = OrderedCollector<(line: String, at: Date)>()
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", script],
            cwd: nil, environment: nil,
            onStdoutLine: { frame, at in
                let line = String(decoding: frame, as: UTF8.self)
                collector.append((line, at))
            }
        )
        try await Task.sleep(for: .milliseconds(50))
        let lines = collector.elements
        
        // Then
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(lines.map(\.line) == ["line1", "line2", "line3"])
        #expect(lines.count == 3)
        let gap1 = lines[1].at.timeIntervalSince(lines[0].at)
        let gap2 = lines[2].at.timeIntervalSince(lines[1].at)
        #expect(gap1 > 0.1, "line1→2 gap \(gap1)s is too short: line callbacks seem batch-flushed")
        #expect(gap2 > 0.1, "line2→3 gap \(gap2)s is too short: line callbacks seem batch-flushed")
    }
    
    @Test("a trailing fragment without a newline is flushed too")
    func onStdoutLineFlushesTrailingPartialLine() async throws {
        // Given
        let collector = OrderedCollector<String>()
        _ = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", "printf 'no-newline-tail'"],
            cwd: nil, environment: nil,
            onStdoutLine: { frame, _ in
                let line = String(decoding: frame, as: UTF8.self)
                collector.append(line)
            }
        )
        
        // When
        try await Task.sleep(for: .milliseconds(50))
        
        // Then
        #expect(collector.elements == ["no-newline-tail"])
    }
    
    @Test("the line callback sees every byte of stdout, the premise for deleting raw re-parsing")
    func lineCallbackSeesEveryByteOfStdout() async throws {
        // Given
        let collector = OrderedCollector<Data>()
        let script = "printf 'a\\n\\nbb\\nccc'"
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", script],
            cwd: nil, environment: nil,
            onStdoutLine: { frame, _ in collector.append(frame) }
        )
        try await Task.sleep(for: .milliseconds(50))
        let fed = collector.elements.reduce(Data()) { joined, frame in joined + frame }
        let stdoutWithoutNewlines = Data(result.stdoutData.filter { byte in byte != UInt8(ascii: "\n") })
        
        // Then
        #expect(fed == stdoutWithoutNewlines, "the line callback missed part of stdout, which breaks the premise for deleting raw re-parsing")
    }
    
    @Test("a variable arrives as it was written, in the characters it was written with", arguments: ["\u{C1A1}", "\u{1109}\u{1169}\u{11BC}", "caf\u{E9}"])
    func variableArrivesAsWritten(text: String) async throws {
        // Given
        
        // When
        let result = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", "printf %s \"$WORD\""],
            cwd: nil, environment: ["WORD": text])
        
        // Then
        #expect(Array(result.stdout.utf8) == Array(text.utf8))
    }
    
    @Test("a word, a variable or a folder that holds a null character starts nothing and exits 127")
    func nullCharacterStartsNothing() async throws {
        // Given
        
        // When
        let results = [
            try await Subprocess.run(executable: "/bin/echo", arguments: ["a\0b"], cwd: nil, environment: nil),
            try await Subprocess.run(executable: "/bin/echo", arguments: [], cwd: nil, environment: ["A": "a\0b"]),
            try await Subprocess.run(executable: "/bin/echo", arguments: [], cwd: "/\0", environment: nil),
            try await Subprocess.run(executable: "", arguments: [], cwd: nil, environment: nil)
        ]
        
        // Then
        #expect(results.map(\.exitCode) == [127, 127, 127, 127])
        #expect(results.allSatisfy { result in result.stderr.hasPrefix("forge: cannot start") && result.stdout.isEmpty })
    }
    
    @Test("an end by a signal is 128 and the signal's number")
    func signalIsToldApartFromStatus() async throws {
        // Given
        
        // When
        let killed = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", "kill -9 $$"], cwd: nil, environment: nil)
        let exited = try await Subprocess.run(
            executable: "/bin/sh", arguments: ["-c", "exit 9"], cwd: nil, environment: nil)
        
        // Then
        #expect(killed.exitCode == 137)
        #expect(exited.exitCode == 9)
    }
    
    @Test("a name without a slash is a program on the PATH the command is given, whatever it is spelled as")
    func nameIsLookedUpOnTheGivenPath() async throws {
        // Given
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("forge-subproc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        
        // Without an interpreter line, as `execvp` runs one.
        for name in ["A=1", "-i"] {
            let file = folder.appendingPathComponent(name)
            try "echo ran $1".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        
        // When
        let results = [
            try await Subprocess.run(executable: "A=1", arguments: ["one"], cwd: nil, environment: ["PATH": folder.path]),
            try await Subprocess.run(executable: "-i", arguments: ["two"], cwd: nil, environment: ["PATH": folder.path]),
            try await Subprocess.run(executable: "sh", arguments: [], cwd: nil, environment: ["PATH": folder.path])
        ]
        
        // Then
        #expect(results.map(\.stdout) == ["ran one\n", "ran two\n", ""])
        #expect(results.map(\.exitCode) == [0, 0, 127])
    }
    
    @Test("a process that is stopped still runs, and one that ended before it was asked about is told of")
    func endIsToldApartFromStop() async throws {
        // Given
        func start(_ command: String...) throws -> ChildProcess {
            try ChildProcess(
                command: command,
                cwd: nil,
                environment: ["PATH": "/bin:/usr/bin"],
                standardInput: nil,
                standardOutput: STDOUT_FILENO,
                standardError: STDERR_FILENO
            )
        }
        
        let stopped = try start("sleep", "60")
        let exits = OrderedCollector<Int32>()
        stopped.onExit { code in exits.append(code) }
        
        // When
        kill(stopped.processIdentifier, SIGSTOP)
        try await Task.sleep(for: .milliseconds(100))
        
        let isRunning = stopped.isRunning
        kill(stopped.processIdentifier, SIGKILL)
        
        let gone = try (0..<50).map { index in try start("sh", "-c", "exit \(index)") }
        try await Task.sleep(for: .milliseconds(300))
        
        for process in gone { process.onExit { code in exits.append(code) } }
        
        let deadline = ContinuousClock.now + .seconds(20)
        
        while exits.elements.count < 51, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        
        // Then
        #expect(isRunning)
        #expect(exits.elements.sorted() == Array(0..<50) + [137])
    }
    
    @Test("without a text the command reads an end at once")
    func inputIsEmptyWithoutText() async throws {
        // Given
        
        // When
        let result = try await Subprocess.run(executable: "/bin/cat", arguments: [], cwd: nil, environment: nil)
        
        // Then
        #expect(result.exitCode == 0)
        #expect(result.stdout.isEmpty)
    }
    
    // MARK: - Public
    // MARK: - Private
}
