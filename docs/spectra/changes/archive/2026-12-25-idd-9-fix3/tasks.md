## 1. What the third verify found

- [x] 1.1 The lookup of a DOI is as it was before issue #9; verified by the difference to 1.17.2 and `testAShortDOIIsFoundAndLookedUp`
- [x] 1.2 Nothing is created without a complete check: only DOIs are compared; verified by `testATextThatIsNotADOIIsNotCompared`
- [x] 1.3 Nothing is created without a complete check: an import names the references that it leaves out; verified by `testAReferenceWithoutADOIIsFoundByItsTitle` and `testAnImportSaysWhatTheLocalDatabaseCouldNotAnswer`
