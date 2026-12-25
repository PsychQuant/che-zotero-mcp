## 1. What the first verify found

- [x] 1.1 Nothing is created without a complete check: the check knows more spellings of a DOI, looks for the DOI that the registry names, and keeps the newer of two states; verified by the tests of the Examples "last of many items", "two DOIs of one paper" and "two checks at the same time"
- [x] 1.2 Nothing is created without a complete check: an import compares its list and the personal library by the stated rules; verified by the tests of the Examples "one DOI twice in a list", "local copy in the trash or in a group" and "reference without a DOI"
- [x] 1.3 Nothing is created without a complete check: an import does not repeat a failed check; verified by the test of the Example "server during an import"
- [x] 1.4 The other tools read the local database as before, because the import has its own query; verified by the difference to the base of `ZoteroReader.swift`
