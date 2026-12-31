//
//  StatusCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/8/26.
//

import ArgumentParser
import Forge
import Foundation

struct StatusCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Show how the daemon stands, its effective config, and runtime counts.",
        discussion: """
            `state` is one of
              starting   something the config names is on its way
              ready      all of it is there. A service that starts by what is
                         sent to it, or that was shut down, is not missed
              degraded   something is not there: a service that failed or does
                         not register, a table that was skipped, the file of a
                         schedule or of the policy that does not read, or a
                         pattern left out of the policy. Each is listed with
                         the reason and the end of its log
              stopping   the daemon is ending
            """
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Flag(help: """
        Wait until the state is no longer `starting`, and up to 10 seconds for \
        a daemon to answer. Exits 0 where it is `ready` and 1 where it is not.
        """)
    var wait: Bool = false
    
    @Flag(help: "Emit JSON.")
    var json: Bool = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "status", token: nil)
        
        switch wait ? settled(client) : client.send("daemon.status") {
        case let .err(type, message):
            if type == "ClientError" {
                reportNotRunning(instance: global.instance, socketPath: client.socketPath)
            }
            
            client.fail(type: type, message: message)
        
        case let .ok(result):
            if json {
                result.printJSON()
            } else {
                printPlain(result)
            }
            
            if wait, state(of: result) != .ready { throw ExitCode.failure }
        }
    }
    
    // MARK: - Private
    private func settled(_ client: Client) -> RPCResult {
        let deadline = ContinuousClock.now + .seconds(10)
        var hasAnswered = false
        
        while true {
            let result = client.send("daemon.status")
            
            switch result {
            case let .ok(status) where state(of: status) == .starting:
                hasAnswered = true
            
            case .err("ClientError", _) where !hasAnswered && ContinuousClock.now < deadline:
                break
            
            default:
                return result
            }
            
            Thread.sleep(forTimeInterval: 0.1)
        }
    }
    
    private func state(of result: JSONValue) -> DaemonState? {
        result["state"]?.stringValue.flatMap(DaemonState.init)
    }
    
    private func printPlain(_ result: JSONValue) {
        if let state = result["state"]?.stringValue { print("state:\(pad("state"))\(state)") }
        
        for row in result["reasons"]?.arrayValue ?? [] {
            let name = row["table"]?.stringValue
                ?? row["schedule"]?.stringValue.map { path in "schedule \(path)" }
                ?? row["policy"]?.stringValue.map { path in "policy \(path)" }
            
            for (index, line) in (Shortfall(row)?.lines ?? []).enumerated() {
                print(index == 0 ? "  [\(name ?? "?")] \(line)" : "      \(line)")
            }
        }
        
        if let daemon = result["daemon"] {
            for key in ["instance", "version", "socket", "pid", "started_at", "uptime_s"] {
                if let value = daemon[key] { print("\(key):\(pad(key))\(value.plainText)") }
            }
        }
        
        if
            let config = result["config"],
            let values = config["values"]?.arrayValue
        {
            let toml = config["toml"]?.stringValue ?? "(none)"
            
            print("\nconfig (toml: \(toml)):")
            
            let maxKey = values.compactMap { value in value["key"]?.stringValue?.count }.max() ?? 0
            
            for value in values {
                let key = value["key"]?.stringValue ?? "?"
                let text = value["value"]?.stringValue ?? "?"
                let source = value["source"]?.stringValue ?? "?"
                let gap = String(repeating: " ", count: maxKey - key.count)
                
                print("  \(key)\(gap)  = \(text)  ← \(source)")
            }
        }
        
        if let runtime = result["runtime"]?.objectValue {
            print("\nruntime:")
            
            if let schedules = runtime["schedules"]?.objectValue {
                let enabled = schedules["enabled"]?.plainText ?? "0"
                let total = schedules["total"]?.plainText ?? "0"
                
                print("  schedules: \(enabled)/\(total) enabled")
            }
            
            if let services = runtime["services"]?.arrayValue, !services.isEmpty {
                print("  services:")
                
                let width = services.compactMap { service in service["name"]?.stringValue?.count }.max() ?? 0
                
                for service in services {
                    let name = service["name"]?.stringValue ?? "?"
                    let gap = String(repeating: " ", count: width - name.count)
                    
                    print("    \(name)\(gap)  \(standing(of: service))")
                }
            }
        }
    }
    
    private func standing(of service: JSONValue) -> String {
        let state = service["state"]?.stringValue ?? "?"
        
        switch state {
        case "waiting" where service["last_exit_code"] == nil:
            return "waiting, and not tried yet: what is sent to it starts it"
        
        case "waiting":
            return "waiting: what is sent to it starts it"
        
        case "running" where service["registered"]?.boolValue != true:
            return "running, not registered"
        
        default:
            return state
        }
    }
    
    private func pad(_ key: String) -> String {
        String(repeating: " ", count: max(1, 12 - key.count))
    }
    
    private func reportNotRunning(instance: String?, socketPath: String) {
        if
            let home = try? Instance.home(instance: instance),
            let data = try? Data(contentsOf: Instance.runtimeInfo(in: home)),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            let message = "daemon not reachable at \(socketPath) but runtime.json exists "
                + "(pid \(object["pid"] ?? "?"), started \(object["started_at"] ?? "?")); "
                + "it likely crashed without a clean shutdown\n"
            
            FileHandle.standardError.write(Data(message.utf8))
        } else {
            let message = "no daemon for this instance: socket \(socketPath) is not listening "
                + "(start one with `forge serve`)\n"
            
            FileHandle.standardError.write(Data(message.utf8))
        }
    }
}
