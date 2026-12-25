## Problem

Before it creates a collection or an item, a tool looks for one that exists already. This check misses things and fails without a word (issue #9).

- The list of collections is read up to the first page of 25, so a second collection with the same name is created.
- A failed check counts as "there is none".
- The check by DOI uses the quick search of the server, which looks at titles, creators, years and full text but not at the DOI field. It finds almost nothing, even when it does not fail.
- The three imports ask the local database, and an error of that database counts as "not in Zotero" too.

## Root Cause

Every step of the check turns "I do not know" into "no": a missing page, an HTTP error, an answer that cannot be parsed, a locked database, and a search that does not cover the DOI.

## Proposed Solution

Lists are read to the end, with the same rules as the list of child items. The server cannot search for a DOI, so the first check reads all items of the library and remembers their DOIs; a later check reads only what changed since then. When the check fails, nothing is created and the error says so. An import says in its result how many references the local database could not answer.

## Success Criteria

- The tests of the Examples in `DuplicateCheckTests` pass, with a fake server whose quick search does not look at DOIs.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - New: Tests/CheZoteroMCPTests/DuplicateCheckTests.swift
  - Modified: Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/ZoteroReader.swift, Sources/CheZoteroMCPCore/Server.swift, Sources/CheZoteroMCPCore/Server+WriteHandlers.swift, Sources/CheZoteroMCPCore/Server+Helpers.swift, Sources/CheZoteroMCPCore/Server+AcademicHandlers.swift, Sources/CheZoteroMCPCore/Server+ReferenceHandlers.swift, Sources/CheZoteroMCPCore/AcademicSearchClient.swift, Sources/CheZoteroMCPCore/DOIResolver.swift, Sources/CheZoteroMCPCore/ReferenceResolver.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, README.md, CHANGELOG.md
