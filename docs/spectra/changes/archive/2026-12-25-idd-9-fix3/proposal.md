## Problem

The third verify of issue #9 found that the change also altered how DOIs are looked up at the registries. That was not asked for: short DOIs and addresses with a `#` part were no longer found, and the comparison of papers changed without a requirement. It also found that a text such as `n/a` in the field `DOI` counted as a DOI, and that an import did not name the references that it left out.

## Root Cause

The lookup and the check for duplicates used one function for reading a DOI.

## Proposed Solution

The lookup, and the way an import of DOIs drops the same DOI from its list, are as they were before. Only the check for duplicates compares the spellings of a DOI. It ignores a text that is not a DOI, and an import of references or a CV names what it leaves out.

## Success Criteria

- The files of the lookup differ from 1.17.2 only in the session that tests pass in.
- The new Examples have tests in `DuplicateCheckTests`, and they fail without the code that they cover.

## Impact

- Affected specs: web-api-item-writes
- Affected code:
  - Modified: Sources/CheZoteroMCPCore/DOIResolver.swift, Sources/CheZoteroMCPCore/AcademicSearchClient.swift, Sources/CheZoteroMCPCore/Server+AcademicHandlers.swift, Sources/CheZoteroMCPCore/Server+ReferenceHandlers.swift, Sources/CheZoteroMCPCore/Server+Helpers.swift, Sources/CheZoteroMCPCore/ZoteroWebAPI.swift, Tests/CheZoteroMCPTests/DuplicateCheckTests.swift, Tests/CheZoteroMCPTests/FakeZotero.swift, CHANGELOG.md
