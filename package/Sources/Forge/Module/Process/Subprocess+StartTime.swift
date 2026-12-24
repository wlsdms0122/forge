//
//  Subprocess+StartTime.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Darwin

extension Subprocess {
    // When the process that has the pid now started, as the system recorded
    // it; nil where none has it.
    static func startTime(of pid: pid_t) -> Date? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)

        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }

        return Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec))
    }
}
