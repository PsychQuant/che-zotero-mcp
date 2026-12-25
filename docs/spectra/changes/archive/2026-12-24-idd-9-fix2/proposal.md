## Problem

The second verify of issue #9 found that the lookup of a DOI at the registries accepts more spellings since the first correction, and no requirement says so. A DOI with `#` or `?` from an address was cut off in some requests, and a label without a DOI could create an item without a title, because Crossref answers a request without a DOI with a list of works.

## Root Cause

The function that takes off the address was made common to the check and the lookup, without the rules for the way back into an address.

## Proposed Solution

One requirement states how a DOI is read and sent. Every registry gets the DOI through the same function, and a text that is not a DOI stops before the first request. The requirement about the check says what an import counts as one DOI and how it compares titles.

## Success Criteria

- The new Examples have tests in `DuplicateCheckTests`, and they fail without the code that they cover.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Sources/CheZoteroMCPCore/DOIResolver.swift, Sources/CheZoteroMCPCore/Server+AcademicHandlers.swift, Sources/CheZoteroMCPCore/AcademicSearchClient.swift, Tests/CheZoteroMCPTests/DuplicateCheckTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift
