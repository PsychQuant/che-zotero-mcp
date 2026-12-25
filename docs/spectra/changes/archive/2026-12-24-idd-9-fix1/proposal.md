## Problem

The first verify of issue #9 found behaviour that the specification does not state: how an import compares the DOIs of its list, how it compares titles, and what it does when a check fails. It also found that the local check of an import counts items in the trash and in group libraries, that a failed read of the library is repeated for every DOI of a list, and some spellings and second names of a DOI that the check misses.

## Root Cause

The imports ask the local database with the queries of the search tools, which look at every library and at the trash. The rules for the comparison of a DOI existed in several places.

## Proposed Solution

One query reads the DOIs and titles of the personal library that are not in the trash. One function removes what stands in front of a DOI, for the check and for the registries. After a failed check, an import does not ask the server again. The requirement states these rules, and that the check and the creation are two requests.

## Success Criteria

- The new Examples have tests in `DuplicateCheckTests`, and they fail without the code that they cover.
- The search and reading tools read the local database as before.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/ZoteroReader.swift, Sources/CheZoteroMCPCore/DOIResolver.swift, Sources/CheZoteroMCPCore/Server.swift, Sources/CheZoteroMCPCore/Server+Helpers.swift, Sources/CheZoteroMCPCore/Server+AcademicHandlers.swift, Sources/CheZoteroMCPCore/Server+ReferenceHandlers.swift, Tests/CheZoteroMCPTests/DuplicateCheckTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift
