## Problem

Before a merge deletes duplicates, it looks for changes that Zotero has not synced yet, because the server does not know them. The check of issue #7 has gaps:

- It reads only `~/Zotero/zotero.sqlite`. When Zotero uses another data folder and an old database is still there, the check passes, and unsynced attachments and notes below a duplicate are deleted at the next sync.
- It does not look at the item to keep. When a person put it in the trash and Zotero has not synced that, everything the merge puts on it disappears with it.
- The texts do not say to quit Zotero, which locks its database while it is open.
- No test covers a lock that starts after a connection already answered a query.

## Root Cause

The check used the connection that the server opened for its searches, and asked only about the child items of the duplicates.

## Proposed Solution

The merge finds the data folder of every Zotero profile in the app's own settings (`profiles.ini` and `prefs.js`), opens those databases for each check, and asks about the kept item too. When it cannot tell which folder Zotero uses, it stops. The tool description, the errors, the README and the changelog give the order: sync, quit Zotero, merge.

## Success Criteria

- The tests of the Examples in `UnsyncedChangesTests` and `MergeChildItemsTests` pass.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - New: Sources/CheZoteroMCPCore/ZoteroProfiles.swift, Tests/CheZoteroMCPTests/UnsyncedChangesTests.swift
  - Modified: Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/ZoteroReader.swift, Sources/CheZoteroMCPCore/Server.swift, Sources/CheZoteroMCPCore/Server+WriteHandlers.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, Tests/CheZoteroMCPTests/MergeChildItemsTests.swift, README.md, CHANGELOG.md
