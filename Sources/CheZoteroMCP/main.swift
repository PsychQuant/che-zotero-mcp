// Sources/CheZoteroMCP/main.swift
import Foundation
import CheZoteroMCPCore

// Before the server exists: it opens the Zotero database, contacts the Web API and reads standard input.
if CommandLine.arguments.contains("--version") {
    print(CheZoteroMCPVersion.current)
    exit(0)
}

do {
    let server = try await CheZoteroMCPServer()
    try await server.run()
} catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
