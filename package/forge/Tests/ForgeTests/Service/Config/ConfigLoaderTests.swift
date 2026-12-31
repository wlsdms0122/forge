//
//  ConfigLoaderTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ConfigLoader Tests")
struct ConfigLoaderTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("cfg")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("A numeric env var that is not the number its key takes is refused by its name")
    func invalidEnvironmentNumberIsRefused() throws {
        // Given
        let home = try temporary.make("home")
        defer { try? FileManager.default.removeItem(at: home) }
        
        // When
        for (name, text) in [("FORGE_LOG_MAXIMUM_BYTES", "abc"), ("FORGE_POOL_MAXIMUM_CONCURRENT_STEPS", "0")] {
            let error = #expect(throws: ConfigError.self) {
                try ConfigLoader.loadWithSources(configPath: nil, instanceHome: home, environment: [name: text])
            }
            
            // Then
            #expect(error?.message.contains(name) == true)
        }
        
        let validConcurrency = try ConfigLoader.loadWithSources(configPath: nil, instanceHome: home,
            environment: ["FORGE_POOL_MAXIMUM_CONCURRENT_STEPS": "8"])
        let concurrency = try #require(validConcurrency.entries.first { entry in entry.key == "pool.maximum_concurrent_steps" })
        #expect(concurrency.source.label == "environment (FORGE_POOL_MAXIMUM_CONCURRENT_STEPS)")
        #expect(concurrency.value == "8")
        let runtimeOverride = try ConfigLoader.loadWithSources(configPath: nil, instanceHome: home,
            environment: ["FORGE_STATE": "/tmp/rt"])
        #expect(runtimeOverride.entries.first { entry in entry.key == "state_directory" } == nil)
        #expect(runtimeOverride.entries.first { entry in entry.key == "socket" } == nil)
    }
    
    @Test("A number of the file that is not positive is refused by its key")
    func numberThatIsNotPositiveIsRefused() throws {
        // Given
        let directory = try temporary.make("poolzero")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try writeTOML("[pool]\nmaximum_concurrent_steps = 0\n", in: directory)
        
        // When
        let error = #expect(throws: ConfigError.self) { try ConfigLoader.parse(url) }
        
        // Then
        #expect(error?.message.contains("maximum_concurrent_steps") == true)
    }
    
    @Test("The session sizes are read from the file, and are none where it is silent")
    func sessionSizesAreReadFromTheFile() throws {
        // Given
        let directory = try temporary.make("session")
        let home = try temporary.make("session-home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let url = try writeTOML("[session]\ncontext_limit = 120000\n", in: directory)
        
        // When
        let configuration = try ConfigLoader.build(file: try ConfigLoader.parse(url), tomlDirectory: directory, instanceHome: home, environment: [:])
        
        // Then
        #expect(configuration.session.contextLimit == 120_000)
        #expect(configuration.session.coldCompactFloor == nil)
        #expect(configuration.session.retentionDays == 7)
        #expect(configuration.session.compactionPrompt == nil)
    }
    
    @Test("The compaction prompt is the file the session settings name, beside the toml where the path is relative")
    func compactionPromptIsReadFromTheFileNamed() throws {
        // Given
        let directory = try temporary.make("prompt")
        let home = try temporary.make("prompt-home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let url = try writeTOML("[session]\ncompaction_prompt = \"summary.md\"\n", in: directory)
        try "Sum it up.".write(to: directory.appendingPathComponent("summary.md"), atomically: true, encoding: .utf8)
        
        // When
        let sut = try ConfigLoader.build(file: try ConfigLoader.parse(url), tomlDirectory: directory, instanceHome: home, environment: [:]).session
        
        // Then
        #expect(sut.compactionPrompt?.path == directory.appendingPathComponent("summary.md").path)
        #expect(try sut.summaryCompaction().request == "Sum it up.")
        #expect(try ForgeConfig.SessionConfig().summaryCompaction().request == CompactionPrompt.text)
    }
    
    @Test("A compaction prompt file that is missing or holds nothing is refused")
    func compactionPromptWithoutAPromptIsRefused() throws {
        // Given
        let directory = try temporary.make("no-prompt")
        defer { try? FileManager.default.removeItem(at: directory) }
        let empty = directory.appendingPathComponent("empty.md")
        try "\n".write(to: empty, atomically: true, encoding: .utf8)
        
        // When
        
        // Then
        #expect(throws: ConfigError.self) {
            _ = try ForgeConfig.SessionConfig(compactionPrompt: directory.appendingPathComponent("gone.md")).summaryCompaction()
        }
        #expect(throws: ConfigError.self) {
            _ = try ForgeConfig.SessionConfig(compactionPrompt: empty).summaryCompaction()
        }
    }
    
    @Test("With no configuration, convention defaults take effect")
    func conventionDefaultsWhenSilent() throws {
        // Given
        let directory = try temporary.make("conv")
        let home = try temporary.make("home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let url = try writeTOML("[pool]\nmaximum_concurrent_steps = 2\n", in: directory)
        let configuration = try ConfigLoader.build(file: try ConfigLoader.parse(url), tomlDirectory: directory, instanceHome: home, environment: [:])
        
        // When
        
        // Then
        #expect(configuration.workingDirectory?.path == home.appendingPathComponent("document").path)
        #expect(configuration.policyDirectory?.path == home.appendingPathComponent("policy").path)
        #expect(configuration.stateDirectory.path == home.appendingPathComponent("state").path)
        #expect(configuration.logJSONL.path == home.appendingPathComponent("log/forge.log.jsonl").path)
        #expect(configuration.pool.maximumConcurrentSteps == 2)
        #expect(!(configuration.workingDirectory!.path.hasPrefix(directory.path)), "the working directory must not be tied to the config.toml location")
    }
    
    @Test("[directory] and [log] tables override the instance-home defaults")
    func directoryAndLogTablesOverride() throws {
        // Given
        let directory = try temporary.make("ovr")
        let home = try temporary.make("home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let url = try writeTOML("""
        [directory]
        working = "./doc"
        policy  = "./pol"

        [log]
        jsonl     = "./logs/f.jsonl"
        error     = "./logs/e.log"
        maximum_bytes = 12345
        """, in: directory)
        let configuration = try ConfigLoader.build(file: try ConfigLoader.parse(url), tomlDirectory: directory, instanceHome: home, environment: [:])
        
        // When
        
        // Then
        #expect(configuration.stateDirectory.path == home.appendingPathComponent("state").path)
        #expect(configuration.workingDirectory?.path == directory.appendingPathComponent("doc").path)
        #expect(configuration.policyDirectory?.path == directory.appendingPathComponent("pol").path)
        #expect(configuration.logJSONL.path == directory.appendingPathComponent("logs/f.jsonl").path)
        #expect(configuration.errorLog.path == directory.appendingPathComponent("logs/e.log").path)
        #expect(configuration.logMaximumBytes == 12345)
    }
    
    @Test("[provider.<name>] parses into the provider list, the singular spelling every config uses")
    func providerTableParses() throws {
        // Given
        let directory = try temporary.make("prov")
        let home = try temporary.make("prov-home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let url = try writeTOML("""
        [provider.claude]
        kind = "claude"
        executable = "/tmp/agent-stub"
        """, in: directory)
        
        // When
        let configuration = try ConfigLoader.build(file: try ConfigLoader.parse(url), tomlDirectory: directory, instanceHome: home, environment: [:])
        
        // Then: a parsed provider must replace the builtin default, or a stub
        // executable in config silently falls through to the real CLI
        let provider = try #require(configuration.providers.first { provider in provider.name == "claude" })
        #expect(provider.backend == .claude(executable: "/tmp/agent-stub"))
    }
    
    @Test("a provider forge cannot build is skipped and the rest stay")
    func undecodableProviderIsSkipped() throws {
        // Given
        let directory = try temporary.make("prov-skip")
        let home = try temporary.make("prov-skip-home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let url = try writeTOML("""
        [provider.claude]
        kind = "claude"
        
        [provider.local]
        kind = "openai-compat"
        """, in: directory)
        
        // When
        let configuration = try ConfigLoader.build(file: try ConfigLoader.parse(url), tomlDirectory: directory, instanceHome: home, environment: [:])
        
        // Then
        #expect(configuration.providers == [ProviderConfig(name: "claude", backend: .claude(executable: "claude"))])
        #expect(configuration.skipped.map(\.warning) == [
            "forge: [provider.local]: openai-compat requires 'endpoint', the base URL; skipped\n"
        ])
    }
    
    @Test("the provider API key comes from its environment variable")
    func providerAPIKeyComesFromEnvironment() throws {
        // Given
        let directory = try temporary.make("prov-key")
        let home = try temporary.make("prov-key-home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let url = try writeTOML("""
        [provider.local]
        kind = "openai-compat"
        endpoint = "http://localhost:11434/v1"
        """, in: directory)
        
        // When
        let configuration = try ConfigLoader.build(
            file: try ConfigLoader.parse(url),
            tomlDirectory: directory,
            instanceHome: home,
            environment: ["FORGE_PROVIDER_LOCAL_API_KEY": "secret"]
        )
        
        // Then
        let endpoint = try #require(URL(string: "http://localhost:11434/v1"))
        #expect(configuration.providers == [ProviderConfig(name: "local", backend: .openAICompatible(endpoint: endpoint, apiKey: "secret"))])
    }
    
    @Test("When TOML is silent, environment variables win")
    func environmentStandsWhereTOMLIsSilent() throws {
        // Given
        let directory = try temporary.make("env")
        let home = try temporary.make("home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let url = try writeTOML("", in: directory)
        let configuration = try ConfigLoader.build(
            file: try ConfigLoader.parse(url), tomlDirectory: directory, instanceHome: home,
            environment: ["FORGE_WORKING_DIRECTORY": "/abs/doc"])
        
        // When
        
        // Then
        #expect(configuration.workingDirectory?.path == "/abs/doc")
        #expect(configuration.policyDirectory?.path == home.appendingPathComponent("policy").path)
    }
    
    @Test(
        "A key the loader does not read is refused, naming the table and the keys it reads",
        arguments: [
            ("[directory]\nroot = \"doc\"", "config [directory]: unknown key 'root'; known keys: package, policy, working"),
            ("[pool]\nmaximum = 3\nsteps = 2", "config [pool]: unknown keys 'maximum', 'steps'"),
            ("[session]\nlimit = 3", "config [session]: unknown key 'limit'; known keys: cold_compact_floor, compaction_prompt, context_limit, default_model, retention_days"),
            ("[service.bot]\ncommand = [\"x\"]\ncwd = \"/\"", "config [service.bot]: unknown key 'cwd'"),
            ("[logs]\njsonl = \"x\"", "config top level: unknown key 'logs'")
        ]
    )
    func anUnknownKeyIsRefused(toml: String, message: String) throws {
        // Given
        let directory = try temporary.make("unknown")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try writeTOML(toml, in: directory)
        
        // When
        let refusal = #expect(throws: ConfigError.self) { try ConfigLoader.parse(url) }
        
        // Then
        #expect(refusal?.message.hasPrefix(message) == true, "\(refusal?.message ?? "")")
    }
    
    @Test(
        "A value of another type than its key takes is refused, not dropped",
        arguments: [
            ("[log]\nmaximum_bytes = \"10\"", "config [log]: 'maximum_bytes' must be integer, given string"),
            ("[directory]\nworking = 3", "config [directory]: 'working' must be string, given integer"),
            ("directory = \"doc\"", "config top level: 'directory' must be table, given string"),
            ("[service.bot]\ncommand = [\"a\", 1]", "config [service.bot]: 'command' must be an array of strings"),
            (
                "[service.bot]\ncommand = [\"a\"]\n[service.bot.environment]\nLEVEL = 3",
                "config [service.bot.environment]: 'LEVEL' must be string, given integer"
            ),
            (
                "[provider.claude]\nkind = \"claude\"\ntimeout = 30",
                "config [provider.claude]: 'timeout' must be string, given integer"
            )
        ]
    )
    func aMistypedValueIsRefused(toml: String, message: String) throws {
        // Given
        let directory = try temporary.make("mistyped")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try writeTOML(toml, in: directory)
        
        // When
        let refusal = #expect(throws: ConfigError.self) { try ConfigLoader.parse(url) }
        
        // Then
        #expect(refusal?.message == message)
    }
    
    @Test("A file that is not TOML is refused as config")
    func aFileThatIsNotTOMLIsRefused() throws {
        // Given
        let directory = try temporary.make("syntax")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try writeTOML("[directory\nworking = 1", in: directory)
        
        // When
        let refusal = #expect(throws: ConfigError.self) { try ConfigLoader.parse(url) }
        
        // Then
        #expect(refusal?.message.hasPrefix("config \(url.path): ") == true, "\(refusal?.message ?? "")")
    }
    
    @Test("A file that is not UTF-8 is refused as config")
    func aFileThatIsNotUTF8IsRefused() throws {
        // Given
        let url = try temporary.file("latin.toml")
        try Data([0x23, 0x20, 0xE9, 0x0A]).write(to: url)
        
        // When
        let refusal = #expect(throws: ConfigError.self) { try ConfigLoader.parse(url) }
        
        // Then
        #expect(refusal?.message.hasPrefix("config \(url.path): ") == true, "\(refusal?.message ?? "")")
    }
    
    @Test(
        "A path written as nothing is refused, not read as the default",
        arguments: [
            ("[directory]\nworking = \"\"", "config [directory]: 'working' is an empty path"),
            ("[directory]\npolicy = \"\"", "config [directory]: 'policy' is an empty path"),
            ("[log]\njsonl = \"\"", "config [log]: 'jsonl' is an empty path"),
            ("[log]\nerror = \"\"", "config [log]: 'error' is an empty path"),
            ("[session]\ncompaction_prompt = \"\"", "config [session]: 'compaction_prompt' is an empty path"),
            (
                "[service.bot]\ncommand = [\"a\"]\nworking_directory = \"\"",
                "config [service.bot]: 'working_directory' is an empty path"
            ),
            ("[service.bot]\ncommand = [\"a\"]\nlog_file = \"\"", "config [service.bot]: 'log_file' is an empty path")
        ]
    )
    func anEmptyPathIsRefused(toml: String, message: String) throws {
        // Given
        let url = try writeTOML(toml, in: try temporary.make("empty"))
        
        // When
        let refusal = #expect(throws: ConfigError.self) { try ConfigLoader.parse(url) }
        
        // Then
        #expect(refusal?.message == message)
    }
    
    @Test("A config path named with no file behind it is refused")
    func aNamedConfigPathWithNoFileIsRefused() throws {
        // Given
        let directory = try temporary.make("missing")
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("absent.toml").path
        
        // When
        let refusal = #expect(throws: ConfigError.self) {
            _ = try ConfigLoader.loadResolved(configPath: path, instanceHome: directory)
        }
        
        // Then
        #expect(refusal?.message == "config \(path): no such file")
    }
    
    @Test("With no config path named, an instance home with no config.toml takes the defaults")
    func noNamedPathAndNoFileTakesTheDefaults() throws {
        // Given
        let directory = try temporary.make("absent-home")
        defer { try? FileManager.default.removeItem(at: directory) }
        
        // When
        let sut = try ConfigLoader.resolveConfigPath(nil, instanceHome: directory)
        
        // Then
        #expect(sut == nil)
    }
    
    @Test("default_model resolves from TOML before environment and validates provider")
    func defaultModelResolvesAndValidates() throws {
        // Given
        let directory = try temporary.make("default-model")
        let home = try temporary.make("default-model-home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let url = try writeTOML("""
        [provider.first]
        kind = "claude"
        [provider.second]
        kind = "agy"
        [session]
        default_model = "second:gemini-4-neon"
        """, in: directory)
        
        // When
        let (configuration, report) = try ConfigLoader.loadResolved(
            configPath: url.path,
            instanceHome: home,
            environment: ["FORGE_SESSION_DEFAULT_MODEL": "first"]
        )
        
        // Then
        #expect(configuration.session.defaultModel == (try ModelReference("second:gemini-4-neon")))
        #expect(report.entries.contains { entry in
            guard case .toml = entry.source else { return false }
            
            return entry.key == "session.default_model"
                && entry.value == "second:gemini-4-neon"
                && !entry.isReadAtStart
        })
    }
    
    @Test("default_model refuses invalid spelling or an unconfigured provider")
    func defaultModelRefusesInvalidOrMissingProvider() throws {
        // Given
        let directory = try temporary.make("default-model-bad")
        let home = try temporary.make("default-model-bad-home")
        defer { for folder in [directory, home] { try? FileManager.default.removeItem(at: folder) } }
        let missing = try writeTOML("""
        [provider.first]
        kind = "claude"
        [session]
        default_model = "other"
        """, in: directory)
        
        // When / Then
        #expect(throws: ConfigError.self) {
            _ = try ConfigLoader.loadResolved(configPath: missing.path, instanceHome: home, environment: [:])
        }
        
        let malformed = try writeTOML("""
        [session]
        default_model = "claude:"
        """, in: directory)
        #expect(throws: ConfigError.self) {
            _ = try ConfigLoader.loadResolved(configPath: malformed.path, instanceHome: home, environment: [:])
        }
        
        let empty = try writeTOML("""
        [session]
        default_model = ""
        """, in: directory)
        #expect(throws: ConfigError.self) {
            _ = try ConfigLoader.loadResolved(configPath: empty.path, instanceHome: home, environment: [:])
        }
        
        let environmentEmpty = try writeTOML("", in: directory)
        let (unsetConfig, _) = try ConfigLoader.loadResolved(
            configPath: environmentEmpty.path,
            instanceHome: home,
            environment: ["FORGE_SESSION_DEFAULT_MODEL": ""]
        )
        #expect(unsetConfig.session.defaultModel == nil)
    }
    
    // MARK: - Public
    // MARK: - Private
    
    private func writeTOML(_ body: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent("config.toml")
        try body.write(to: url, atomically: true, encoding: .utf8)
        
        return url
    }
}
