## Problem

The merge action of `zotero_find_duplicates` deletes the duplicates without looking at what is below them. The Zotero server deletes every attachment and note below an item together with it, at once and not by way of the trash. After a merge, the PDFs, their annotations and the notes of the duplicates are gone, and the result does not say so.

## Root Cause

A merge carries over tags, collections and fields. It never asks the server for the child items. Each duplicate is deleted with its own version number, which does not change when something is added below it, so the server cannot stop the deletion of a child item that the merge did not see. A step that fails does not stop the steps after it.

## Proposed Solution

- The merge reads every child item of every duplicate, those in the trash too, and refuses to start when it cannot see all of them. That includes an API key without access to notes, because the server leaves notes out of its answers to such a key and still deletes them.
- It moves each child item to the kept item. The item stays the same: its key, file, annotations and text do not change.
- Before the deletion it reads the duplicates, their child items and the kept item again.
- It deletes all duplicates in one request that the server refuses when anything in the library changed since that last look.
- It stops at the first step that fails or whose result is unknown, deletes nothing after that, and reports what it did.

## Success Criteria

- The tests of the Examples in `MergeChildItemsTests` and `ItemWriteTests` pass.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - New: Sources/CheZoteroMCPCore/DuplicateMerge.swift, Tests/CheZoteroMCPTests/MergeChildItemsTests.swift
  - Modified: Sources/CheZoteroMCPCore/Server+WriteHandlers.swift, Sources/CheZoteroMCPCore/Server.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, Tests/CheZoteroMCPTests/ItemWriteTests.swift, CHANGELOG.md
