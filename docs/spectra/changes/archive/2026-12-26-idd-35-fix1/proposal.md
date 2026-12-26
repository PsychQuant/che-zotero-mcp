## Problem

After a restart of the server, `zotero_semantic_search` has the stored index but not the model, and fails until the index is built again (#18). And now that a model can be loaded, two things show that no one could reach before: while an index is built, the program takes more memory with every text of another length (15 GB after 60 abstracts), and an error of MLX ends the whole server.

## Root Cause

Only `zotero_build_index` loaded the model. MLX keeps the memory of each calculation for one of the same size and has no low limit of its own, and it ends the program on an error that nobody handles.

## Proposed Solution

Whoever needs the model loads it, once for all who ask at the same time, and not when the server starts. A failure gives the reason, and the next call tries again. The memory that MLX keeps is limited, and its errors become errors of the tool. An index of another model is named as the reason why there is nothing to search.

## Success Criteria

- The tests in `SemanticSearchTests` pass, also those that load the model, each with a limit of 4 GB for the memory.

## Impact

- Affected specs: semantic-search
- Affected code:
  - New: Sources/CheZoteroMCPCore/LoadedOnce.swift
  - Modified: Sources/CheZoteroMCPCore/EmbeddingManager.swift, Sources/CheZoteroMCPCore/Server+ZoteroHandlers.swift, Tests/CheZoteroMCPTests/SemanticSearchTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, README.md, CHANGELOG.md
