# concurrent-calls Specification

## Purpose

What happens when a client calls several tools at the same time.

## Requirements

### Requirement: Calls at the same time do not end the server

The server answers a call before the ones before it are finished. Tools that read the local Zotero library, or that search the index of semantic search or build it, SHALL give each call its answer when they are called at the same time, and SHALL NOT end the server. This does not cover the graph tools, `graph_import_from_zotero` included, which use a graph without a lock. A search during a build SHALL use the index as it is at that moment. Two builds at the same time SHALL both be done, and the stored index SHALL be complete afterwards. While the model is being loaded, tools that do not need it SHALL NOT wait for it.

#### Scenario: Several calls come at once

- **WHEN** a client sends several calls of these tools and does not wait for the answers
- **THEN** each call gets its answer and the server goes on

##### Example: reading the library

- **GIVEN** a library with 30 papers
- **WHEN** 100 searches and 100 requests for the recent items are made at once
- **THEN** each answer has the papers

##### Example: reading, writing and storing

- **GIVEN** an empty index
- **WHEN** 4000 vectors are added at once, while others are compared and the index is stored
- **THEN** the index has 4000 vectors, and so has the stored one after it was stored four times at once

##### Example: two builds and a search

- **GIVEN** a library with 40 papers and an index of it
- **WHEN** the index is built twice at once, and 20 searches are made in the meantime
- **THEN** both builds report 40 items, each search finds 40, and so does a search after a restart

##### Example: while the model is loading

- **GIVEN** a stored index, and a search that waits for the model to be loaded
- **WHEN** `zotero_search` is called, and two vectors of the index are compared
- **THEN** both are done while the search still waits
