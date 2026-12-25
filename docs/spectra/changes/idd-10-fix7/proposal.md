## Problem

The question about My Publications is not complete, and one sentence of it is not true. It says that the merge takes nothing out of My Publications, but a duplicate that is there is deleted. It says that what the merge writes and moves can become public, but not that this includes what the kept item had before. The requirement and the test for an unclear answer about the trash were removed together with a table, although the program still stops there.

## Root Cause

The texts were written from what the merge writes, not from what a user has after it. The table that was removed was the only place with the rule for the trash.

## Proposed Solution

The error, the tool description, the README and the changelog say what others may see after the merge, which duplicates leave My Publications, and that the kept item does not take their place. The rule for the trash is part of the requirement about items that a merge refuses, with a test. Status 400 counts as "nothing below it" only for an attachment that can have no annotations. When a merge stops and asks does not change.

## Success Criteria

- `MergeContentTests` and `MergeChildItemsTests` check each of these sentences and answers.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/Server.swift, Tests/CheZoteroMCPTests/MergeContentTests.swift, Tests/CheZoteroMCPTests/MergeChildItemsTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, README.md, CHANGELOG.md
