## 1. Test setup

- [x] 1.1 The handlers run in a test against an in-process fake of the Web API and a temporary database, without a request that leaves the process and without a file of the home folder; verified by the tests in `ItemWriteTests` running that way

## 2. Adding to a collection

- [x] 2.1 Adding to a collection keeps the other collections; verified by a test for each of its two Examples in `ItemWriteTests`, with its spectra-scenario marker, failing before the change and passing after it
- [x] 2.2 A changed item is never overwritten: a 412 is reported as a version conflict; verified by the test for its Example, with its spectra-scenario marker, failing before the change and passing after it
- [x] 2.3 Content without a readable list is not written; verified by the test for its Example, with its spectra-scenario marker, failing before the change and passing after it

## 3. The same defect elsewhere

- [x] 3.1 Merging duplicates uses the server's content; verified by a test for each of its three Examples, with its spectra-scenario marker, failing before the change and passing after it
- [x] 3.2 Title normalization does not overwrite a newer title; verified by the test for its Example, with its spectra-scenario marker, failing before the change and passing after it
- [x] 3.3 No other tool writes a value read from the local database to an item that exists; verified by reading every caller of `patchItem`, `updateTags`, `addItemToCollection` and `deleteItem`
