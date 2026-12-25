## 1. The check before something is created

- [x] 1.1 Nothing is created without a complete check: the list of collections is read to the end, and one in the trash or at another place does not count; verified by the tests of the Examples of "The collection exists already" in `DuplicateCheckTests`
- [x] 1.2 Nothing is created without a complete check: an item is found by its DOI in all items of the library, and later checks read only what changed; verified by the tests of the Examples of "An item with the DOI exists already" in `DuplicateCheckTests`
- [x] 1.3 Nothing is created without a complete check: a check that fails is an error and nothing is created, and an import says what the local database could not answer; verified by the tests of the Examples of "The check cannot be made" in `DuplicateCheckTests`
- [x] 1.4 The tool descriptions, README.md and CHANGELOG.md say how the check works and that the first one reads the whole library
