## Problem

Two calls at the same time can end the whole server. All released versions do so when two tools read the library at once (#38), and since a model can be loaded, also a search during a build and two builds at once. The test for a model that cannot be loaded passes only when `mlx.metallib` is beside the test program, so it fails in a clean build. Some sentences are not exact: a search without an index does not load the model, and `mlx.metallib` can be there and be damaged.

## Root Cause

The server answers several calls at once, but the connection to the library was opened without the mutex of SQLite, and the index was a dictionary without a lock. The limit for the memory was set before the part that the test replaces, and setting it uses the GPU.

## Proposed Solution

The connection uses the mutex of SQLite. The index has a lock that is held only while it is read or changed, not while the model is loaded or used, and not while the index is stored. The first use of MLX is part of loading the model.

## Success Criteria

- The tests in `SemanticSearchTests` pass in a clean build without `mlx.metallib`, and those that load the model with it.
- 400 calls at once that read a library do not end the program, in 20 of 20 attempts.

## Impact

- Affected specs: concurrent-calls, semantic-search
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/ZoteroReader.swift, Sources/CheZoteroMCPCore/EmbeddingManager.swift, Tests/CheZoteroMCPTests/SemanticSearchTests.swift, README.md, CHANGELOG.md
