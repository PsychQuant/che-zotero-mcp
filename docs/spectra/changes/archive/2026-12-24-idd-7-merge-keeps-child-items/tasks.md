## 1. Tests that fail before the fix

- [x] 1.1 The fake Web API lists child items page by page, deletes everything below a deleted item, deletes several items with the version of the library, hides notes from a key without access, and lets a chosen request fail; verified by the tests of 1.2 to 1.5
- [x] 1.2 A merge keeps the child items: a test for each of its five Examples in `MergeChildItemsTests`, with its spectra-scenario marker
- [x] 1.3 A merge that cannot finish deletes nothing: a test for each of its seven Examples in `MergeChildItemsTests`, with its spectra-scenario marker
- [x] 1.4 A change during a merge stops the deletion: a test for each of its four Examples in `MergeChildItemsTests`, with its spectra-scenario marker
- [x] 1.5 A merge refuses items that it cannot carry over: a test for each of the four new Examples in `MergeChildItemsTests`, with its spectra-scenario marker

## 2. The merge

- [x] 2.1 `ZoteroWebAPI` reads a complete list of child items, says whether the key can read notes, and deletes several items with the version of the library; verified by the tests of 1.2 to 1.5
- [x] 2.2 `DuplicateMerge` reads, writes, moves, checks again and deletes in that order and stops at the first step without a clear success; verified by the tests of 1.2 to 1.4
- [x] 2.3 Merging duplicates uses the server's content, and A changed item is never overwritten: a changed duplicate is an error; verified by `testMergeDoesNotDeleteADuplicateThatChanged`
- [x] 2.4 The tool description, the text of the scan and CHANGELOG.md say that attachments and notes are moved
