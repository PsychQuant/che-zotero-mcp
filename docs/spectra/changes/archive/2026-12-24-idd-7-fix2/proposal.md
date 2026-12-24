## Problem

The second verify of issue #7 found a way to lose a child item that the server cannot see. An attachment or note that exists only in the Zotero app on this computer, because it is not synced yet, is not in the server's list. When Zotero syncs after the merge and learns that the duplicate was deleted, it deletes everything below it, that child item too.

It also found that some texts of a stopped merge did not match the specification: a stop at the last check with nothing written, a missing parameter, and an Example that forbade advice which is true.

## Root Cause

The merge asked the server only. The Zotero app marks an item with changes that it has not sent as not synced, and the merge did not look.

## Proposed Solution

The merge looks for unsynced attachments and notes below each duplicate in the local database, before it writes and again right before the deletion, and stops when there is one or when it cannot read the database. The texts follow the specification, and the Examples say what the program says.

## Success Criteria

- The tests of the Examples in `MergeChildItemsTests` and `ItemWriteTests` pass.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/ZoteroReader.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/Server+WriteHandlers.swift, Sources/CheZoteroMCPCore/Server.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, Tests/CheZoteroMCPTests/ItemWriteTests.swift, Tests/CheZoteroMCPTests/MergeChildItemsTests.swift, README.md, CHANGELOG.md
