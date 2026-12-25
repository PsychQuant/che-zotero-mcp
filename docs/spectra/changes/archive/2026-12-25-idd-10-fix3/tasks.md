## 1. What the third verify found

- [x] 1.1 A merge loses no content without a word: a merge that stops lists everything that the merge it proposes loses; verified by `testAStoppedMergeListsEverythingThatDropFieldsWouldLose` and `testARefusedWriteListsTheValuesOfTheDuplicates`
- [x] 1.2 A merge that cannot finish deletes nothing: a child item that got a relation is read again before it is moved; verified by `testARelationToANoteOfADuplicateDoesNotStopTheMerge`
- [x] 1.3 Merging duplicates uses the server's content, and A change during a merge stops the deletion: both say what `drop_fields` changes; the test of the public functions looks for `computeMerge` again; verified by the existing tests and `testTheLibraryHasNoFunctionThatTakesACallersList`
