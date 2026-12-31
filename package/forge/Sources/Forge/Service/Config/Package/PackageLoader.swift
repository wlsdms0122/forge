//
//  PackageLoader.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation
import TOMLKit

/// Reads the packages in a folder. What does not read is left out and told,
/// and keeps no daemon from starting.
struct PackageLoader {
    private struct Manifest {
        // MARK: - Property
        let name: String
        let directory: URL
        let table: ConfigTable
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    static let format = 1
    
    let directory: URL
    
    // MARK: - Initializer
    init(directory: URL) {
        self.directory = directory
    }
    
    // MARK: - Public
    /// The packages of the folder but those `enabled` says `false` of. One that
    /// does not read goes by the name of its folder, there and where it is told.
    func load(enabled: [String: Bool]) -> PackageSet {
        let disabled = Set(enabled.filter { _, isEnabled in !isEnabled }.keys)
        var manifests: [Manifest] = []
        var skipped: [String: [String]] = [:]
        
        for (name, folder) in folders() {
            do throws(PackageError) {
                manifests.append(try manifest(in: folder))
            } catch {
                skipped[name, default: []].append(error.message)
            }
        }
        
        var packages: [Package] = []
        
        for (name, manifests) in Dictionary(grouping: manifests, by: \.name) where !disabled.contains(name) {
            if manifests.count == 1 {
                packages.append(read(manifests[0]) { reason in skipped[name, default: []].append(reason) })
            } else {
                let folders = manifests.map(\.directory.path).joined(separator: ", ")
                
                skipped[name, default: []].append("more than one package has the name: \(folders)")
            }
        }
        
        for (name, isEnabled) in enabled where isEnabled && skipped[name] == nil {
            guard !packages.contains(where: { package in package.name == name }) else { continue }
            
            skipped[name] = ["no package of the name is in \(directory.path)"]
        }
        
        return PackageSet(
            packages: packages.sorted { left, right in left.name < right.name },
            disabled: disabled,
            skipped: skipped
                .filter { name, _ in !disabled.contains(name) }
                .sorted { left, right in left.key < right.key }
                .flatMap { name, reasons in
                    reasons.map { reason in SkippedTable(table: "package.\(name)", reason: reason) }
                }
        )
    }
    
    // MARK: - Private
    /// Each folder under the name it has here, a link followed to the end: what
    /// it leads to later is another folder. A link that leads nowhere is among
    /// them, as a package that does not read.
    private func folders() -> [(name: String, folder: URL)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        
        return names
            .filter { name in !name.hasPrefix(".") }
            .sorted()
            .map { name in
                let folder = directory.appendingPathComponent(name).resolvingSymlinksInPath()
                
                // As a base of a relative path, a URL that does not end in a
                // slash would lose its last part.
                return (name, URL(fileURLWithPath: folder.path, isDirectory: true))
            }
            .filter { _, folder in
                var isDirectory: ObjCBool = false
                let isThere = FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory)
                
                return isDirectory.boolValue || !isThere
            }
    }
    
    private func manifest(in directory: URL) throws(PackageError) -> Manifest {
        let file = directory.appendingPathComponent("package.toml")
        
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw PackageError("no package at \(directory.path): there is no package.toml")
        }
        
        do {
            let table = ConfigTable(
                try TOMLTable(string: String(contentsOf: file, encoding: .utf8)),
                file: file.path
            )
            
            guard let format = try table.int("format") else {
                throw PackageError("\(file.path): 'format' is required")
            }
            
            guard format == Self.format else {
                throw PackageError(
                    "\(file.path): format \(format) is not one this forge reads, which is \(Self.format)"
                )
            }
            
            guard let name = try table.string("name") else {
                throw PackageError("\(file.path): 'name' is required")
            }
            
            guard Package.isName(name) else {
                throw PackageError("\(file.path): '\(name)' is no name of a package")
            }
            
            return Manifest(name: name, directory: directory, table: table)
        } catch let error as PackageError {
            throw error
        } catch let error as ConfigError {
            throw PackageError(error.message)
        } catch {
            throw PackageError("\(file.path): \(error)")
        }
    }
    
    private func read(_ manifest: Manifest, skip: (String) -> Void) -> Package {
        for key in manifest.table.keys where !["format", "name", "service", "schedule"].contains(key) {
            skip("'\(key)' is not known to this forge")
        }
        
        var package = Package(
            name: manifest.name,
            directory: manifest.directory,
            services: services(manifest, skip: skip)
        )
        
        package.schedules = schedules(manifest) { name, reason in
            skip(reason)
            
            if let name { package.skippedSchedules.insert("\(manifest.name):\(name)") }
        }
        
        return package
    }
    
    /// `skip` hears of each table that gives no schedule, and without a name of
    /// what is written in the place of all.
    private func schedules(_ manifest: Manifest, skip: (_ name: String?, _ reason: String) -> Void) -> [DeclaredSchedule] {
        do {
            guard let written = try manifest.table.table("schedule") else { return [] }
            
            let tables = written.keys.compactMap { name in
                do {
                    return try written.table(name).map { table in try ScheduleTable(name, table) }
                } catch {
                    skip(name, "\(error)")
                    
                    return nil
                }
            }
            
            return ScheduleTable.schedules(
                tables,
                in: manifest.directory.appendingPathComponent("package.toml"),
                of: manifest.name
            ) { name, reason in skip(name, "[schedule.\(name)]: \(reason)") }
        } catch {
            skip(nil, "\(error)")
            
            return []
        }
    }
    
    private func services(_ manifest: Manifest, skip: (String) -> Void) -> [ServiceConfig] {
        do {
            guard let services = try manifest.table.table("service") else { return [] }
            
            return services.keys.compactMap { name in
                do {
                    return try services.table(name).map { table in
                        try ServiceTable(name, table).declared(under: manifest.directory)
                    }
                } catch let error as ServiceDeclarationError {
                    skip("[service.\(name)]: \(error.message)")
                } catch {
                    skip("\(error)")
                }
                
                return nil
            }
        } catch {
            skip("\(error)")
            
            return []
        }
    }
}
