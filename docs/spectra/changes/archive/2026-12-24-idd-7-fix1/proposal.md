## Problem

The first verify of issue #7 found places where the specification and the program say different things, or where the text of a stopped merge is not true in every case:

- No read of the Web API client accepts a cached answer any more. The specification says so for a merge only.
- A merge that stops always said that the same merge can be run again. After a deletion that was done but got no answer, that run fails with 404.
- A read that fails before the first write did not say that nothing was changed.
- The version number that the deletion carries matters when there are several duplicates. No Example has several.

## Root Cause

The cache policy is set where every request is made. The advice was one fixed sentence. The other two are omissions.

## Proposed Solution

The specification states the cache rule for every read. The advice depends on the step that failed. Every error before the first write says that nothing was changed.

## Success Criteria

- The tests of the Examples in `MergeChildItemsTests` and `ItemWriteTests` pass.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, Tests/CheZoteroMCPTests/ItemWriteTests.swift, Tests/CheZoteroMCPTests/MergeChildItemsTests.swift, CHANGELOG.md
