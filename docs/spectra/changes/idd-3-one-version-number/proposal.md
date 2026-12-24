## Problem

The program states several version numbers at once: its requests to OpenAlex, doi.org, Crossref and Airiti carry a `User-Agent` with 1.3.3, 1.12.0, 1.13.0 or 1.15.0, while the program is 1.17.2.

## Root Cause

Each request has the number as text of its own, and a release does not change them.

## Proposed Solution

One constant holds the number, and everything that states it reads that constant.

## Success Criteria

- The test of the Example in `VersionFlagTests` passes, and fails on the code before the change.

## Impact

- Affected specs: command-line
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/Version.swift, Sources/CheZoteroMCPCore/AcademicSearchClient.swift, Sources/CheZoteroMCPCore/DOIResolver.swift, Sources/CheZoteroMCPCore/ReferenceResolver.swift, Tests/CheZoteroMCPTests/VersionFlagTests.swift
