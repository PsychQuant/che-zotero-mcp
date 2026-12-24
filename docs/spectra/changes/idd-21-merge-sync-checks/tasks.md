## 1. What a merge checks on this computer

- [x] 1.1 A merge waits for changes that Zotero has not synced: `ZoteroProfiles` finds the database of every profile, and the merge stops when one is not certain; verified by the tests of the four Examples of "Zotero keeps its data in another folder" in `UnsyncedChangesTests`
- [x] 1.2 A merge waits for changes that Zotero has not synced: unsynced changes to the kept item stop the merge before the first write and before the deletion; verified by the tests of the four Examples of "The kept item has changes that the server does not know" in `UnsyncedChangesTests`
- [x] 1.3 A test for a database that is locked after a first query, in `UnsyncedChangesTests`
- [x] 1.4 The tool description, the errors, README.md and CHANGELOG.md say to sync, then quit Zotero, then merge
