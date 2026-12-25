## Problem

The specification and the changelog say that tools which read the library do not end the server when they are called at the same time. `graph_import_from_zotero` reads the library and also changes the graph, which has no lock (#39), so the sentence is not true for it.

## Root Cause

The requirement named the tools by what they read, and one of them also changes something that is not protected.

## Proposed Solution

The requirement leaves out the tools that use the graph. The changelog names them as a known issue. The version becomes 1.19.0. No code changes except the version number.

## Success Criteria

- `CheZoteroMCP --version`, the changelog, the README and the manifest of the `.mcpb` say 1.19.0.
- The requirement and the changelog do not claim anything about the graph tools that #39 contradicts.

## Impact

- Affected specs: concurrent-calls
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/Version.swift, mcpb/manifest.json, README.md, CHANGELOG.md
