//
//  ScheduleFieldOptions.swift
//  ForgeCLI
//
//  Created by JSilver on 12/31/26.
//

import ArgumentParser
import Foundation
import Forge

/// What is given of a schedule as it is made and as it is changed.
struct ScheduleFieldOptions: ParsableArguments {
    // MARK: - Property
    @Option(help: "Repeat every interval (30s 5m 1h 2d).")
    var every: String?
    
    @Option(help: "Repeat at wall-clock 'HH:mm' (24h). Requires --timezone; combine with --days.")
    var at: String?
    
    @Option(help: "Weekdays for --at, comma-separated (mon,tue,wed,thu,fri,sat,sun). Omit for every day.")
    var days: String?
    
    @Option(help: "Fire once at wall-clock 'yyyy-MM-dd HH:mm:ss'. Requires --timezone.")
    var once: String?
    
    @Option(help: "Fire once, this much from now (30s 5m 1h 2d).")
    var after: String?
    
    @Option(help: "IANA timezone (e.g. Asia/Seoul). Required with --at / --once; rejected otherwise.")
    var timezone: String?
    
    @Option(help: "Workflow inputs as a JSON object.")
    var inputs: String?
    
    @Option(help: "Concurrency policy: queue | skip | replace.")
    var concurrency: String?
    
    var params: [String: JSONValue] {
        var params: [String: JSONValue] = [:]
        
        if let every { params["every"] = .string(every) }
        if let at { params["at"] = .string(at) }
        if let once { params["once"] = .string(once) }
        if let after { params["after"] = .string(after) }
        if let timezone { params["timezone"] = .string(timezone) }
        
        if let days {
            params["days"] = .array(
                days
                    .split(separator: ",")
                    .map { day in day.trimmingCharacters(in: .whitespaces) }
                    .filter { day in !day.isEmpty }
                    .map(JSONValue.string)
            )
        }
        
        if let inputs { params["inputs"] = JSONValue(objectArgument: inputs, flag: "--inputs") }
        if let concurrency { params["concurrency"] = .string(concurrency) }
        
        return params
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
