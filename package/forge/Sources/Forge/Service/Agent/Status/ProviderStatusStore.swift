//
//  ProviderStatusStore.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Holds in-memory status snapshots for configured providers, caching active
/// probes within a TTL and coalescing concurrent probes per provider.
actor ProviderStatusStore {
    private struct Entry {
        // MARK: - Property
        let name: String
        let configuration: BackendConfiguration
        var backend: any Backend
        let generation: UInt64
        var installation: ProviderSection<BackendInstallation>
        var login: ProviderSection<BackendLogin>
        var quota: ProviderSection<QuotaSnapshot>
        var lastCheckedAt: Date?
        var inFlight: Task<Void, Never>?
        
        var hasActiveProbe: Bool {
            backend is any InstallationReportingBackend
                || backend is any LoginReportingBackend
                || backend is any QuotaProbingBackend
        }
        
        // MARK: - Initializer
        init(
            name: String,
            configuration: BackendConfiguration,
            backend: any Backend,
            generation: UInt64
        ) {
            self.name = name
            self.configuration = configuration
            self.backend = backend
            self.generation = generation
            self.installation = backend is any InstallationReportingBackend ? .supported() : .unsupported
            self.login = backend is any LoginReportingBackend ? .supported() : .unsupported
            self.quota = backend is any QuotaReportingBackend ? .supported() : .unsupported
        }
        
        // MARK: - Public
        func status(asOf now: Date) -> ProviderStatus {
            let resolvedQuota = ProviderSection(
                isSupported: quota.isSupported,
                value: quota.value?.resolved(asOf: now),
                error: quota.error
            )
            
            return ProviderStatus(
                name: name,
                kind: configuration.kind,
                installation: installation,
                login: login,
                quota: resolvedQuota
            )
        }
        
        // MARK: - Private
    }
    
    private enum SectionOutcome<Value: Sendable>: Sendable {
        case value(Value)
        case failure(ProviderProbeFailure)
    }
    
    private struct ProbeOutcome: Sendable {
        // MARK: - Property
        let installation: SectionOutcome<BackendInstallation>?
        let login: SectionOutcome<BackendLogin>?
        let quota: SectionOutcome<QuotaSnapshot>?
        let skippedDependents: Bool
        let finishedAt: Date
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    static let defaultCacheTTL: Duration = .seconds(60)
    
    private let cacheTTLSeconds: TimeInterval
    private let probeTimeout: Duration
    private let now: @Sendable () -> Date
    
    private var entries: [String: Entry] = [:]
    private var nextGeneration: UInt64 = 1
    
    // MARK: - Initializer
    init(
        providers: [ProviderConfig] = [],
        backends: BackendRegistry = BackendRegistry([:]),
        cacheTTL: Duration = defaultCacheTTL,
        probeTimeout: Duration = ProviderProbe.defaultTimeout,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.cacheTTLSeconds = Self.seconds(of: cacheTTL)
        self.probeTimeout = probeTimeout
        self.now = now
        
        var initial: [String: Entry] = [:]
        
        for provider in providers {
            guard let backend = try? backends.resolve(provider: provider.name) else { continue }
            
            initial[provider.name] = Entry(
                name: provider.name,
                configuration: provider.backend,
                backend: backend,
                generation: nextGeneration
            )
            nextGeneration += 1
        }
        
        self.entries = initial
    }
    
    // MARK: - Public
    /// Reconciles stored state with a reloaded provider list, dropping removed
    /// providers and resetting those whose backend configuration changed.
    func reconcile(with providers: [ProviderConfig], backends: BackendRegistry) {
        let keptNames = Set(providers.map(\.name))
        
        for (name, entry) in entries where !keptNames.contains(name) {
            entry.inFlight?.cancel()
        }
        
        var updated: [String: Entry] = [:]
        
        for provider in providers {
            guard let backend = try? backends.resolve(provider: provider.name) else { continue }
            
            if var existing = entries[provider.name], existing.configuration == provider.backend {
                existing.backend = backend
                updated[provider.name] = existing
            } else {
                entries[provider.name]?.inFlight?.cancel()
                updated[provider.name] = Entry(
                    name: provider.name,
                    configuration: provider.backend,
                    backend: backend,
                    generation: nextGeneration
                )
                nextGeneration += 1
            }
        }
        
        entries = updated
    }
    
    /// Records a passively observed quota snapshot for a provider by merging its groups and windows.
    func recordQuota(
        _ snapshot: QuotaSnapshot,
        for provider: String,
        configuration: BackendConfiguration? = nil
    ) {
        guard var entry = entries[provider], entry.quota.isSupported else { return }
        if let configuration, entry.configuration != configuration { return }
        
        entry.quota.value = entry.quota.value?.merging(snapshot) ?? snapshot.resolved(asOf: .distantPast)
        entry.quota.error = nil
        entries[provider] = entry
    }
    
    /// Returns status for one named provider or all configured providers sorted by name.
    func status(name: String? = nil) async throws -> [ProviderStatus] {
        let targets: [String]
        
        if let name {
            guard entries[name] != nil else {
                throw BackendNotRegistered(
                    "no backend registered for provider '\(name)' (have: \(entries.keys.sorted().joined(separator: ", ")))"
                )
            }
            
            targets = [name]
        } else {
            targets = entries.keys.sorted()
        }
        
        await withTaskGroup(of: Void.self) { group in
            for target in targets {
                group.addTask { [self] in
                    await self.ensureFresh(target)
                }
            }
        }
        
        let current = now()
        
        if let name {
            guard let entry = entries[name] else {
                throw BackendNotRegistered(
                    "no backend registered for provider '\(name)' (have: \(entries.keys.sorted().joined(separator: ", ")))"
                )
            }
            
            return [entry.status(asOf: current)]
        }
        
        return targets.compactMap { target in entries[target]?.status(asOf: current) }
    }
    
    // MARK: - Private
    private func ensureFresh(_ name: String) async {
        guard let entry = entries[name], entry.hasActiveProbe else { return }
        
        if let existing = entry.inFlight {
            await existing.value
            
            return
        }
        
        if let lastCheckedAt = entry.lastCheckedAt, now().timeIntervalSince(lastCheckedAt) < cacheTTLSeconds {
            return
        }
        
        let backend = entry.backend
        let generation = entry.generation
        let timeout = probeTimeout
        let clock = now
        let task = Task { [self] in
            let outcome = await Self.probe(backend: backend, timeout: timeout, now: clock)
            self.apply(outcome, to: name, generation: generation)
        }
        
        entries[name]?.inFlight = task
        
        await task.value
    }
    
    private func apply(_ outcome: ProbeOutcome, to name: String, generation: UInt64) {
        guard var entry = entries[name], entry.generation == generation else { return }
        
        if let installation = outcome.installation, entry.installation.isSupported {
            switch installation {
            case let .value(value):
                entry.installation.value = value
                entry.installation.error = nil
            
            case let .failure(error):
                entry.installation.error = error
            }
        }
        
        if outcome.skippedDependents {
            if entry.login.isSupported { entry.login = .supported() }
            if entry.backend is any QuotaProbingBackend { entry.quota = .supported() }
        } else {
            if let login = outcome.login, entry.login.isSupported {
                switch login {
                case let .value(value):
                    entry.login.value = value
                    entry.login.error = nil
                
                case let .failure(error):
                    entry.login.error = error
                }
            }
            
            if let quota = outcome.quota, entry.quota.isSupported {
                switch quota {
                case let .value(value):
                    entry.quota.value = value
                    entry.quota.error = nil
                
                case let .failure(error):
                    entry.quota.error = error
                }
            }
        }
        
        entry.lastCheckedAt = outcome.finishedAt
        entry.inFlight = nil
        entries[name] = entry
    }
    
    private static func probe(
        backend: any Backend,
        timeout: Duration,
        now: @Sendable () -> Date
    ) async -> ProbeOutcome {
        var installationOutcome: SectionOutcome<BackendInstallation>?
        
        if let reporting = backend as? any InstallationReportingBackend {
            do {
                installationOutcome = .value(try await reporting.probeInstallation(timeout: timeout))
            } catch {
                installationOutcome = .failure(failure(from: error, at: now()))
            }
            
            switch installationOutcome {
            case let .value(value) where !value.installed:
                return ProbeOutcome(
                    installation: installationOutcome,
                    login: nil,
                    quota: nil,
                    skippedDependents: true,
                    finishedAt: now()
                )
            
            case let .failure(error) where error.code == .timeout:
                return ProbeOutcome(
                    installation: installationOutcome,
                    login: nil,
                    quota: nil,
                    skippedDependents: false,
                    finishedAt: now()
                )
            
            default:
                break
            }
        }
        
        async let loginOutcome: SectionOutcome<BackendLogin>? = {
            guard let reporting = backend as? any LoginReportingBackend else { return nil }
            
            do {
                return .value(try await reporting.probeLogin(timeout: timeout))
            } catch {
                return .failure(failure(from: error, at: now()))
            }
        }()
        
        async let quotaOutcome: SectionOutcome<QuotaSnapshot>? = {
            guard let probing = backend as? any QuotaProbingBackend else { return nil }
            
            do {
                return .value(try await probing.probeQuota(timeout: timeout))
            } catch {
                return .failure(failure(from: error, at: now()))
            }
        }()
        
        return ProbeOutcome(
            installation: installationOutcome,
            login: await loginOutcome,
            quota: await quotaOutcome,
            skippedDependents: false,
            finishedAt: now()
        )
    }
    
    private static func failure(from error: any Error, at date: Date) -> ProviderProbeFailure {
        if let probeError = error as? ProviderProbeError {
            return ProviderProbeFailure(code: probeError.code, message: probeError.message, at: date)
        }
        
        let raw = (error as? any ForgeError)?.message ?? String(describing: error)
        
        return ProviderProbeFailure(
            code: .failed,
            message: ProviderProbe.message(raw, fallback: "probe failed"),
            at: date
        )
    }
    
    private static func seconds(of duration: Duration) -> TimeInterval {
        let components = duration.components
        
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
