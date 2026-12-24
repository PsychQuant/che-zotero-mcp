## Problem

The first verify of issue #21 found that the merge stops on some unreadable settings of Zotero that the specification does not name, that the advice in these errors does not help (syncing does not repair a profile that is no longer used), and that a profile whose settings file is a broken link was taken for one that was never started.

## Root Cause

The specification listed only three of the conditions. One text with one advice was used for every reason to stop, and a missing file was told from an unreadable one by a check that says "not there" for both.

## Proposed Solution

The requirement names every condition. An error about the profiles says which profile it is and what to do about it. A profile counts as never started only when its folder can be read and has no settings file.

## Success Criteria

- `testMergeIsRefusedWhenItIsNotCertainWhichDatabaseZoteroUses` passes; it covers every case of the Example.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/ZoteroProfiles.swift, Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/Server.swift, Tests/CheZoteroMCPTests/UnsyncedChangesTests.swift, README.md, CHANGELOG.md
