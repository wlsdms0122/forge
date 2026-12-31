//
//  WorkingDirectory.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

/// Where a daemon resolves the paths it is handed. An absolute path names its
/// file as written, an address of a package the file under that package's
/// folder, and any other relative one the file under the directory.
actor WorkingDirectory {
    struct Entry: Sendable {
        // MARK: - Property
        let path: String
        let size: Int
        let mtime: Date
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let directory: URL?
    
    /// The folder of each package's files, by the name of the package.
    private let packages: [String: URL]
    private let disabled: Set<String>
    
    // MARK: - Initializer
    init(directory: URL?, packages: PackageSet = PackageSet()) {
        self.directory = directory?.standardizedFileURL
        self.packages = Dictionary(uniqueKeysWithValues: packages.packages.map { package in
            (package.name, package.workflowDirectory)
        })
        self.disabled = packages.disabled
    }
    
    // MARK: - Public
    /// The file this path names, or nil where no file is there, a directory
    /// among them.
    func file(at path: String) throws -> URL? {
        guard let url = try url(of: path) else { return nil }
        
        return isFile(url) ? url : nil
    }
    
    /// The words for a path no file was found at.
    nonisolated func absence(of path: String) -> String {
        guard let address = PackageAddress(path), packages[address.name] == nil else {
            return "not found: \(path)"
        }
        
        return disabled.contains(address.name)
            ? "not found: \(path): the package '\(address.name)' is turned off"
            : "not found: \(path): there is no package '\(address.name)'"
    }
    
    func resolve(_ path: String) throws -> URL {
        guard let url = try file(at: path) else {
            throw ResourceError("resource \(absence(of: path))")
        }
        
        return url
    }
    
    func read(_ path: String) throws -> String {
        try text(of: resolve(path), at: path)
    }
    
    /// What the file `read` reads holds, whether or not it is text.
    func data(_ path: String) throws -> Data {
        try data(of: resolve(path), at: path)
    }
    
    /// The folder at a path, or the directory itself without one, joined as the
    /// system reads it: `..` after a link is where the link leads.
    func folder(_ path: String?) throws -> String? {
        guard let path else { return directory?.path }
        
        if let address = PackageAddress(path) {
            guard let folder = packages[address.name] else { throw ResourceError("folder \(absence(of: path))") }
            
            return "\(folder.path)/\(address.path)"
        }
        
        guard !path.isEmpty, !path.hasPrefix("/"), let directory else { return path }
        
        return "\(directory.path)/\(path)"
    }
    
    /// A file the directory hands out as its own: named relative to it, no
    /// hidden part, and not led out of it by a link.
    func readInside(_ path: String) throws -> String {
        guard let url = try fileInside(at: path) else {
            throw ResourceError("resource not found: \(path)")
        }
        
        return try text(of: url, at: path)
    }
    
    /// Every file `readInside` reads.
    func all() -> [Entry] {
        // Paths come back relative to the directory, so one reached through a
        // link lists its files the same.
        guard
            let base = directory?.resolvingSymlinksInPath(),
            let enumerator = FileManager.default.enumerator(atPath: base.path)
        else {
            return []
        }
        
        var entries: [Entry] = []
        
        while let relativePath = enumerator.nextObject() as? String {
            guard
                let file = try? fileInside(at: relativePath),
                let values = try? file.resolvingSymlinksInPath().resourceValues(
                    forKeys: [.fileSizeKey, .contentModificationDateKey]
                )
            else {
                continue
            }
            
            entries.append(
                Entry(
                    path: relativePath,
                    size: values.fileSize ?? 0,
                    mtime: values.contentModificationDate ?? .distantPast
                )
            )
        }
        
        entries.sort { left, right in left.path < right.path }
        
        return entries
    }
    
    // MARK: - Private
    /// A policy matches a workflow by the prefix of its path as written, so a
    /// path never steps back or in place: `bot/../brain/x.yaml` would pass a
    /// grant on `bot/*`.
    ///
    /// Nil where the path is an address and there is no package of its name.
    private func url(of path: String) throws -> URL? {
        let address = PackageAddress(path)
        let absolute = path.hasPrefix("/")
        let parts = (address?.path ?? path).split(separator: "/", omittingEmptySubsequences: false).dropFirst(absolute ? 1 : 0)
        
        guard parts.allSatisfy({ part in !part.isEmpty && part != "." && part != ".." }) else {
            throw ResourceError("path '\(path)' has an empty, '.' or '..' part; a policy matches the path as written")
        }
        
        if absolute { return URL(fileURLWithPath: path) }
        
        if let address { return packages[address.name]?.appendingPathComponent(address.path) }
        
        guard let directory else {
            throw ResourceError("relative path '\(path)' given but working_directory not configured")
        }
        
        return directory.appendingPathComponent(path)
    }
    
    private func fileInside(at path: String) throws -> URL? {
        guard !path.hasPrefix("/") else {
            throw ResourceError("resource path '\(path)' is absolute; a resource is named under the working directory")
        }
        
        guard PackageAddress(path) == nil else {
            throw ResourceError("resource path '\(path)' names a file of a package; a resource is named under the working directory")
        }
        
        guard let url = try url(of: path) else { return nil }
        
        guard !path.split(separator: "/").contains(where: { part in part.hasPrefix(".") }) else {
            throw ResourceError("resource path '\(path)' has a hidden component; hidden files are not resources")
        }
        
        guard isFile(url), let directory else { return nil }
        
        let realBase = directory.resolvingSymlinksInPath().path
        
        guard url.resolvingSymlinksInPath().path.hasPrefix(realBase + "/") else {
            throw ResourceError("resource path '\(path)' resolves outside the working directory via symlink")
        }
        
        return url
    }
    
    private func isFile(_ url: URL) -> Bool {
        let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey])
        
        return values?.isRegularFile == true
    }
    
    private func data(of url: URL, at path: String) throws -> Data {
        do {
            return try Data(contentsOf: url)
        } catch {
            throw ResourceError("resource read failed (\(path)): \(error)")
        }
    }
    
    /// The text of the file as it stands, byte for byte. Foundation's own
    /// reading leaves out a mark of the byte order.
    private func text(of url: URL, at path: String) throws -> String {
        let data = try data(of: url, at: path)
        let text = String(decoding: data, as: UTF8.self)
        
        guard text.utf8.elementsEqual(data) else {
            throw ResourceError("resource read failed (\(path)): the file is not UTF-8 text")
        }
        
        return text
    }
}
