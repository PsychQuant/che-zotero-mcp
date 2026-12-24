## Problem

The second verify of issue #5 found three places where the specification does not say what the program does:

- The public function `computeMerge` returns something else than before and can throw. No requirement says so.
- The specification does not say which type a tag gets when the kept item and a duplicate both have it.
- The specification says that a tool returns an error for a version conflict. For one title and for one deleted duplicate, the tool lists the failure in its result instead.

## Root Cause

`computeMerge` is a helper of the server that was public without a reason, so each change to it changed the interface of the library.

## Proposed Solution

`computeMerge` is no longer public. The specification names the functions that the library no longer offers and what to use instead, which item decides the type of a tag, and where a conflict is reported.

## Success Criteria

- The tests of the Examples in `ItemWriteTests` pass.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/DuplicateDetector.swift, Tests/CheZoteroMCPTests/ItemWriteTests.swift
