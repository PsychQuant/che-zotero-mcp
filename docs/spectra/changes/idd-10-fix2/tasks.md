## 1. What the second verify found

- [x] 1.1 A merge loses no content without a word: creators that the kept item cannot have stop the merge before its first write; verified by the tests of the Examples "creator type" and "creators that it can have"
- [x] 1.2 A merge loses no content without a word: a refused write lists every value that `drop_fields` would lose, and a field that the caller gave up is checked again before the deletion; verified by the tests of the Examples "refused write" and "kept item gets another value during the merge"
- [x] 1.3 A merge refuses items that it cannot carry over: the Example says what happens to unreadable relations of the kept item; verified by `testRelationsThatCannotBeReadStopTheMerge`
