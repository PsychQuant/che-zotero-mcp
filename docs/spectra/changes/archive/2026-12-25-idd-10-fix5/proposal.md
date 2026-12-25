## Problem

A duplicate that is in My Publications and in the trash counts as public. The server shows nothing that is in the trash to others, but keeps the mark. When such a duplicate is merged into a public item, its values become public without a question. The error also says that collections and related items would be public, which the server never shows.

## Root Cause

Whether an item is public was decided from My Publications only, not from the trash too.

## Proposed Solution

A duplicate is public only when it is in My Publications and not in the trash. The requirement has a table of every state of both items, and one test goes through all of them. The texts say what others can see.

## Success Criteria

- `MergeContentTests` goes through every combination of the states and fails without the check.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/MergedContent.swift, Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/Server.swift, Tests/CheZoteroMCPTests/MergeContentTests.swift, README.md, CHANGELOG.md
