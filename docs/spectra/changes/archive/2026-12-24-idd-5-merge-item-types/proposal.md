## Problem

The merge action of `zotero_find_duplicates` used to look the items up in the local database, which leaves out attachments, notes and annotations. Reading them from the Web API removes that limit. A merge carries over tags, collections and fields only, so the file or the text of such an item would be lost when it is deleted.

## Root Cause

The limit was a side effect of the local lookup and was not written down.

## Proposed Solution

The merge checks the type and the lists of every item before it writes, and refuses an item that it cannot carry over completely.

## Success Criteria

- The tests of the Examples in `ItemWriteTests` pass.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/Server+WriteHandlers.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Tests/CheZoteroMCPTests/ItemWriteTests.swift
