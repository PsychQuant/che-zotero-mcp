## Problem

A merge writes values of a duplicate to the kept item without looking at My Publications, which is public. When the kept item is there and the duplicate is not, private values such as `extra` or an abstract become public without a word. Version 1.17.2 does this too, for the twelve fields that it fills.

## Root Cause

The merge only looked at whether it would publish the kept item, not at whether the kept item is public already.

## Proposed Solution

The merge stops before its first write and lists every value that would become public. The caller takes the kept item out of My Publications first, or leaves the fields out with `drop_fields`. One place writes the fields of the kept item and notes which duplicate gives them, so that a field that is added later is covered too.

## Success Criteria

- The new Examples have tests in `MergeContentTests`, one of which goes through every field, and they fail without the check.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/MergedContent.swift, Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/Server.swift, Tests/CheZoteroMCPTests/MergeContentTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, README.md, CHANGELOG.md
