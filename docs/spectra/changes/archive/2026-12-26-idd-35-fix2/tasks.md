## 1. Several calls at once

- [x] 1.1 Calls at the same time do not end the server; verified by `testReadingTheLibraryAtOnce`, `testReadingWritingAndStoringAtOnce`, `testOtherToolsWhileTheModelIsLoading` and, with the real model, `testTwoBuildsAndSearchesAtOnce`

## 2. The model

- [x] 2.1 The model is loaded when it is needed: the first use of MLX is part of it; verified by `testTheModelCannotBeLoaded` and `testMLXWithoutItsGPUCode` in a build without the GPU code
- [x] 2.2 README and CHANGELOG
