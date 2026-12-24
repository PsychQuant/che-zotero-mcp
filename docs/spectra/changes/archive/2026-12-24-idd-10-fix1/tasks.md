## 1. What the first verify found

- [x] 1.1 A change during a merge stops the deletion: a value that another client replaced on the kept item stops it too, and so does a type that has no place for a value; verified by `testNothingIsDeletedWhenTheKeptItemGetsAnotherValue` and `testNothingIsDeletedWhenTheKeptItemCanNoLongerHaveAField`
- [x] 1.2 A merge refuses items that it cannot carry over: relations that cannot be read; verified by `testRelationsThatCannotBeReadStopTheMerge`
- [x] 1.3 A merge loses no content without a word: a refused write lists the values it tried, and lines of a value are indented; verified by the tests of the Examples "creator type", "result lists it" and "text with spaces around it"
