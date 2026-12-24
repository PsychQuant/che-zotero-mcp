## 1. What the first verify found

- [x] 1.1 A key that is not a Zotero key is refused; verified by a test for each of its two Examples in `ItemWriteTests`, with its spectra-scenario marker
- [x] 1.2 A refusal of the server is reported; verified by a test for each of its two Examples in `ItemWriteTests`, with its spectra-scenario marker
- [x] 1.3 The library offers no write of a caller's list; verified by `testTheLibraryHasNoFunctionThatWritesACallersList`
- [x] 1.4 Merging duplicates uses the server's content names the content that a merge carries over; verified by `testMergeKeepsContentThatIsNotSyncedYet`
