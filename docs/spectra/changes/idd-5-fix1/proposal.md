## Problem

The first verify of issue #5 found that the specification and the program say different things in four places:

- Tools report a version conflict for a collection, and name the HTTP status and the key of an item that they cannot read. No requirement says so.
- The library no longer has `addItemToCollection` and `updateTags`, and `computeMerge` takes other items. No requirement says so.
- A merge refuses `keep_key` in `delete_keys`, but only in the same spelling. `KEEP0001?` in the address of a request still means `KEEP0001`, and the kept item was deleted.
- The specification of the merge says that no field is lost. The merge carries over twelve fields.

## Root Cause

The key went into the address of the request as the caller wrote it. The lookup in the local database used to refuse other spellings, as a side effect that was not written down. The other three are omissions in the specification.

## Proposed Solution

The Web API client refuses a key that is not eight capital letters or digits before it sends a request. The specification states the other three as the program does them.

## Success Criteria

- The tests of the Examples in `ItemWriteTests` pass.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, Tests/CheZoteroMCPTests/ItemWriteTests.swift
