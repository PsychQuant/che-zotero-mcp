## Problem

On a new installation `zotero_build_index` always fails, so semantic search cannot be used: the files of `BAAI/bge-m3` are not in the format that the server loads.

## Root Cause

`MLXEmbedders` downloads only `.safetensors` files and `BAAI/bge-m3` has none. Two more defects were hidden behind that: the token positions started at 0 instead of 2, and the vector was taken from a layer that bge-m3 was not trained to use. With both, the similarities differ from those that the authors of the model publish by up to 0.29.

## Proposed Solution

Load the same model from a conversion to `.safetensors`, give the positions, and take the output for the first token.

## Success Criteria

- The tests in `SemanticSearchTests` pass, also those that load the model.

## Impact

- Affected specs: semantic-search
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/EmbeddingManager.swift, Sources/CheZoteroMCPCore/Server.swift, README.md, CHANGELOG.md
  - New: Tests/CheZoteroMCPTests/SemanticSearchTests.swift
