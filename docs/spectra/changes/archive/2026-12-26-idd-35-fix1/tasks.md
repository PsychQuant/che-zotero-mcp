## 1. The model

- [x] 1.1 The model is loaded when it is needed; verified by the tests for its Examples in `SemanticSearchTests`, the one after a restart with the real model
- [x] 1.2 Building the index has a limit for its memory; verified by `testMemoryForTextsOfManyLengths` with the real model
- [x] 1.3 An index of another model is not used, and the search says so; verified by `testIndexOfAnotherModel`
- [x] 1.4 A text becomes the vector that bge-m3 defines for it: no other model can be chosen; verified by the tests for its Examples
- [x] 1.5 README and CHANGELOG
