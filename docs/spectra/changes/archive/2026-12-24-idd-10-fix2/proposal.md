## Problem

The second verify of issues #10 and #13 found that the server accepts an `author` for every item type and stores another creator type where the type has no authors. A merge of an article into a presentation without creators then stops after its first write and says that another client changed the item. It also found that one Example says more than the merge does, and small gaps in what the merge lists.

## Root Cause

The merge relied on the server to refuse a creator type that the item type does not have.

## Proposed Solution

When the item types differ, the merge asks the server for the creator types of the kept item's type and treats other creators like a field without a place: it stops before the first write and lists them.

## Success Criteria

- The new Examples have tests in `MergeContentTests`, and they fail without the code that they cover.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/MergedContent.swift, Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Tests/CheZoteroMCPTests/MergeContentTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift
