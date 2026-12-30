//
//  SpecDirectory.swift
//  Forge
//
//  Created by JSilver on 10/25/26.
//

import Foundation

// A directory of spec files, read again at each reload. A file observed as
// it was at the last read keeps what it decoded to, or the failure the
// ledger holds for it; any other file is read and decoded by the store, and
// a refusal is recorded in the ledger. A directory that does not exist
// holds no file and hides none.
struct SpecDirectory<Value> {
    struct Loaded {
        // MARK: - Property
        let file: ObservedFile
        let value: Value
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    struct Reading {
        // MARK: - Property
        // Every file whose metadata was read, decoded or not.
        let observed: [ObservedFile]
        let loaded: [Loaded]
        // What the scan could not see, a file whose metadata could not be
        // read among them.
        let obstructions: [StoreScan.Obstruction]
        // The obstructions as the store's list reports them.
        let scanFailures: [LoadFailure]
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let directory: URL
    let pathExtension: String
    
    // The word a refusal's announcement names the store by.
    let kind: String
    
    // The files of the last read, and what each that loaded decoded to.
    private var lastObserved: [URL: ObservedFile] = [:]
    private var decoded: [URL: Loaded] = [:]

    // MARK: - Initializer
    init(directory: URL, pathExtension: String = StoreScan.specFileExtension, kind: String) {
        self.directory = directory
        self.pathExtension = pathExtension
        self.kind = kind
    }
    
    // MARK: - Public
    // The files under the directory.
    mutating func read(
        recording ledger: inout LoadFailureLedger,
        decode: (ObservedFile, Data) throws -> Value
    ) -> Reading {
        guard FileManager.default.fileExists(atPath: directory.path) else {
            lastObserved = [:]
            decoded = [:]

            return Reading(observed: [], loaded: [], obstructions: [], scanFailures: [])
        }
        
        var scan = StoreScan(directory: directory, pathExtension: pathExtension)
        let observed = scan.observe()
        var fresh: [URL: Loaded] = [:]
        
        for file in observed {
            let url = file.file.url
            let isUnchanged = lastObserved[url] == file

            if isUnchanged, let existing = decoded[url] {
                fresh[url] = existing

                continue
            }

            if isUnchanged, ledger.reuse(source: file.file.source, mtime: file.mtime) { continue }
            
            do {
                fresh[url] = Loaded(file: file, value: try decode(file, try Data(contentsOf: url)))
            } catch let refusal as LoadRefusal {
                ledger.record(
                    source: file.file.source,
                    reason: refusal.message,
                    mtime: file.mtime,
                    stderrLine: refusal.line
                )
            } catch {
                let reason = LoadFailure.reason(for: error)
                
                ledger.record(
                    source: file.file.source,
                    reason: reason,
                    mtime: file.mtime,
                    stderrLine: "\(kind) load failed (\(file.file.source)): \(reason)"
                )
            }
        }
        
        lastObserved = Dictionary(uniqueKeysWithValues: observed.map { file in (file.file.url, file) })
        decoded = fresh

        return Reading(
            observed: observed,
            loaded: observed.compactMap { file in fresh[file.file.url] },
            obstructions: scan.obstructions,
            scanFailures: scan.obstructions.map { obstruction in obstruction.failure(kind: kind) }
        )
    }
    
    // MARK: - Private
}
