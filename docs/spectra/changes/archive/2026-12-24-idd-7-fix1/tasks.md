## 1. What the first verify found

- [x] 1.1 A read never takes an answer from a cache; verified by `testNoReadAcceptsACachedAnswer`
- [x] 1.2 A merge that cannot finish deletes nothing: every stop says what can be done next, and one before the first write says that nothing was changed; verified by the tests of its Examples in `MergeChildItemsTests`
- [x] 1.3 A change during a merge stops the deletion: a test with two duplicates, and the kept item without a collection or a field that the merge added; verified by the tests of its Examples in `MergeChildItemsTests`
- [x] 1.4 A merge keeps the child items: the sentence about a cache moved to its own requirement
