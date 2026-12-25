## Problem

Whether a merge asks before it writes to something public was decided from the state of the two items alone. What is below them, an attachment or a note in My Publications, was not looked at, so a merge could still make private content public without a question.

## Root Cause

The merge worked out which combinations of states are safe. A state that this reasoning did not know about was treated as safe.

## Proposed Solution

The merge no longer decides what is safe. When one of the items, or anything below one, is in My Publications, in the trash or not, or when the server gives no clear answer about that, the merge stops before its first write. It lists what is there and what it would write and move. The new parameter `allow_my_publications` goes on after the user agreed. A merge without anything in My Publications works as before.

## Success Criteria

- `MergeContentTests` puts each item, attachment, note, image and annotation of a merge into My Publications in turn, and every merge stops before its first write.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/MergedContent.swift, Sources/CheZoteroMCPCore/DuplicateMerge.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/Server.swift, Sources/CheZoteroMCPCore/Server+WriteHandlers.swift, Tests/CheZoteroMCPTests/MergeContentTests.swift, Tests/CheZoteroMCPTests/MergeChildItemsTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, README.md, CHANGELOG.md
