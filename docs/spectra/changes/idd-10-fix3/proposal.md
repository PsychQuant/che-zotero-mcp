## Problem

The third verify of issues #10 and #13 found that a merge which stops for the creators of one duplicate proposes `drop_fields` without saying that this also loses the usable creators of another duplicate. It also found that the error of a refused write says things that are not true, and that a relation to a note of a duplicate stops the merge with a wrong reason.

## Root Cause

The error proposed a merge and listed values that came from another calculation than that merge. The server gives an item a new version number when another item gets a relation to it, and the merge used the old one to move the note.

## Proposed Solution

The error calculates the merge that it proposes and lists everything that this merge loses. A child item that got a relation is read again before it is moved.

## Success Criteria

- The new Examples have tests in `MergeContentTests`, and they fail without the code that they cover.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/MergedContent.swift, Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/Server.swift, Tests/CheZoteroMCPTests/MergeContentTests.swift, Tests/CheZoteroMCPTests/ItemWriteTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, README.md, CHANGELOG.md
