## Problem

`CheZoteroMCP --version` starts the server and reads standard input as requests instead of printing the version. The update check of the plugin's hook gets a JSON-RPC parse error or nothing.

## Root Cause

The entry point does not look at its arguments. The version number is a string inside the server's setup, so nothing else can print it.

## Proposed Solution

The entry point answers `--version` before it creates the server. The number is one constant that the server information also uses.

## Success Criteria

- The tests in `VersionFlagTests` pass, and fail on the code before this change.

## Impact

- Affected specs: command-line
- Affected code:
  - Modified: Sources/CheZoteroMCP/main.swift, Sources/CheZoteroMCPCore/Server.swift
  - New: Sources/CheZoteroMCPCore/Version.swift, Tests/CheZoteroMCPTests/VersionFlagTests.swift
