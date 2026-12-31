//
//  QuotaSnapshot.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Quota groups observed from a backend at a point in time.
struct QuotaSnapshot: Sendable, Equatable {
    // MARK: - Property
    let observedAt: Date
    let groups: [QuotaGroup]
    
    // MARK: - Initializer
    init(
        observedAt: Date,
        groups: [QuotaGroup]
    ) {
        self.observedAt = observedAt
        self.groups = groups
    }
    
    // MARK: - Public
    /// Merges newly observed groups and windows into this snapshot by group name
    /// and window label, ordering each group's windows shortest first.
    func merging(_ incoming: QuotaSnapshot) -> QuotaSnapshot {
        var mergedGroups = groups
        
        for incomingGroup in incoming.groups {
            let incomingWindows = incomingGroup.windows.map { entry in
                QuotaWindowEntry(
                    window: entry.window,
                    remaining: entry.remaining,
                    resetsAt: entry.resetsAt,
                    observedAt: entry.observedAt ?? incoming.observedAt,
                    native: entry.native
                )
            }
            
            if let groupIndex = mergedGroups.firstIndex(where: { existing in existing.name == incomingGroup.name }) {
                var windows = mergedGroups[groupIndex].windows
                
                for entry in incomingWindows {
                    if let windowIndex = windows.firstIndex(where: { existing in existing.window == entry.window }) {
                        windows[windowIndex] = entry
                    } else {
                        windows.append(entry)
                    }
                }
                
                windows.sort { left, right in QuotaWindow.isShorter(left.window, right.window) }
                mergedGroups[groupIndex] = QuotaGroup(name: incomingGroup.name, windows: windows)
            } else {
                let sorted = incomingWindows.sorted { left, right in QuotaWindow.isShorter(left.window, right.window) }
                mergedGroups.append(QuotaGroup(name: incomingGroup.name, windows: sorted))
            }
        }
        
        return QuotaSnapshot(
            observedAt: max(observedAt, incoming.observedAt),
            groups: mergedGroups
        )
    }
    
    /// Sorts windows shortest-first and clears `remaining` and `native` where `resetsAt <= now`.
    func resolved(asOf now: Date) -> QuotaSnapshot {
        QuotaSnapshot(
            observedAt: observedAt,
            groups: groups.map { group in
                let resolvedWindows = group.windows
                    .map { entry -> QuotaWindowEntry in
                        guard let resetsAt = entry.resetsAt, resetsAt <= now else { return entry }
                        
                        return QuotaWindowEntry(
                            window: entry.window,
                            remaining: nil,
                            resetsAt: resetsAt,
                            observedAt: entry.observedAt
                        )
                    }
                    .sorted { left, right in QuotaWindow.isShorter(left.window, right.window) }
                
                return QuotaGroup(name: group.name, windows: resolvedWindows)
            }
        )
    }
    
    // MARK: - Private
}
