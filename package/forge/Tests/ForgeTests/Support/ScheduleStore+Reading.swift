//
//  ScheduleStore+Reading.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation

extension ScheduleStore {
    // MARK: - Public
    /// The store of a daemon that has started, whose settings write no schedule.
    static func started(directory: URL, standingFile: URL) async -> ScheduleStore {
        let store = ScheduleStore(directory: directory, standingFile: standingFile)
        await store.reload(with: DeclaredSchedules())
        
        return store
    }
    
    // MARK: - Private
}
