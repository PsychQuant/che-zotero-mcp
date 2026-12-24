## Problem

The merge action of `zotero_find_duplicates` carries over twelve fields from a fixed list and then deletes the duplicates.

- Everything else of a duplicate disappears without a word: its authors, `extra` with the citation key, language, short title, related items (issue #10).
- A field that the kept item's type does not have counts as empty. For items of different types the merge sends fields that the server refuses, so the merge can never be finished (issue #13).

## Root Cause

A fixed list decides what a merge looks at, and nothing says what is left out. The server gives every field that an item's type can have, empty ones too, but the merge does not tell "empty" from "not there".

## Proposed Solution

The merge goes through everything that the server gives for each duplicate. The kept item gets what it lacks. A value that differs from its own is listed in the result. A value that the kept item cannot have stops the merge before the first write, until the caller names the field in the new parameter `drop_fields`. The check before the deletion uses the same rules.

## Success Criteria

- The tests of the Examples in `MergeContentTests` pass, with a fake server that lists empty fields and refuses fields of another item type.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - New: Sources/CheZoteroMCPCore/MergedContent.swift, Tests/CheZoteroMCPTests/MergeContentTests.swift
  - Modified: Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/DuplicateDetector.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/Server.swift, Sources/CheZoteroMCPCore/Server+WriteHandlers.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, README.md, CHANGELOG.md
