## Problem

The first verify of issues #10 and #13 found that the check before the deletion only looks for something that the kept item lacks. When another client replaces a value on the kept item during the merge, the check passes, and the value of the duplicate is deleted without being listed. It also found that the specification does not state that a merge stops at relations that it cannot read, and some smaller gaps in what the errors say.

## Root Cause

The check used only two of the three outcomes of the comparison: what is missing and what has no place, but not what is different.

## Proposed Solution

The check also stops at a different value that was not there at the first read, because only those are listed for the caller. Spaces around a text do not count as a difference, so that the check cannot stop a merge for ever. The requirements name the unreadable relations and what the errors list.

## Success Criteria

- The new Examples have tests in `MergeContentTests`, and they fail when the comparison ignores the different values, the values without a place, or the spaces.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/MergedContent.swift, Sources/CheZoteroMCPCore/DuplicateMerge.swift, Tests/CheZoteroMCPTests/MergeContentTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, Tests/CheZoteroMCPTests/ItemWriteTests.swift
