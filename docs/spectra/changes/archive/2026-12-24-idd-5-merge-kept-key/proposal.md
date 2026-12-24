## Problem

The merge action of `zotero_find_duplicates` accepts a call in which `keep_key` is also one of `delete_keys`. It then deletes the item that it was asked to keep, and a deletion through the Web API cannot be undone.

## Root Cause

The handler never compares the two arguments.

## Proposed Solution

The merge refuses such a call before it reads or writes anything.

## Success Criteria

- The test of the Example in `ItemWriteTests` passes, and fails on the code before this change.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/Server+WriteHandlers.swift, Tests/CheZoteroMCPTests/ItemWriteTests.swift
