## 1. What a merge does with the content of the duplicates

- [x] 1.1 A merge loses no content without a word: `MergedContent` goes through every value that the server gives, for the write and for the check before the deletion; verified by the tests of the Examples of "The kept item lacks something", "A duplicate has another value" and "Both items have extra or relations" in `MergeContentTests`
- [x] 1.2 A merge loses no content without a word: a value without a place on the kept item stops the merge before the first write, and `drop_fields` leaves it out; verified by the tests of the Examples of "The kept item cannot have a field" in `MergeContentTests`
- [x] 1.3 Merging duplicates uses the server's content: the fake server lists empty fields and refuses a field or a creator type that the item type does not have, and the older tests of the merge still pass
- [x] 1.4 The tool description, README.md and CHANGELOG.md say what is taken over, what is listed and what `drop_fields` does
