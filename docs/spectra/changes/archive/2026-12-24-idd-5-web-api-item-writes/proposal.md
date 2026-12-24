## Problem

`zotero_add_to_collection` takes an item out of collections that the local database does not know yet, and answers that it worked. Merging duplicates and normalizing titles lose tags, fields and titles in the same way.

## Root Cause

The value that is written comes from the local SQLite copy, and the version number comes from a separate, fresh request to the Zotero Web API. A list in a PATCH is the complete new list, so an old list removes what it lacks. The fresh version number also makes the server's own conflict check (412) pass every time.

## Proposed Solution

A write that depends on what the item holds now reads the content and the version number in one Web API response, computes the new value from that content, and sends it with that version number. Old content and a new version number can then no longer meet.

## Non-Goals (optional)

- No automatic retry after a conflict: the caller is told that nothing was written and runs the tool again.
- Child notes and attachments of merged duplicates are not moved; that is a separate issue.

## Success Criteria

- The tests in `ItemWriteTests` pass, and fail on the code before this change.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/DuplicateDetector.swift, Sources/CheZoteroMCPCore/Server+WriteHandlers.swift, Sources/CheZoteroMCPCore/Server.swift, Sources/CheZoteroMCPCore/ConfigManager.swift, Sources/CheZoteroMCPCore/EmbeddingManager.swift
  - New: Tests/CheZoteroMCPTests/ItemWriteTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift
