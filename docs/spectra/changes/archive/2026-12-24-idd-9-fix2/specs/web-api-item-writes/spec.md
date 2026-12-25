## ADDED Requirements

### Requirement: A DOI is looked up as a whole

`academic_lookup_doi`, `zotero_add_item_by_doi` and the imports ask the registries (doi.org, Crossref, OpenAlex and Airiti) for the details of a DOI. They SHALL first take off an address or a label in front of it and read characters that are written with percent signs, in the same way as the check for an existing item. They SHALL write the DOI in the address of the request so that all of it arrives, also `#`, `?` and `%`. A text that does not start with `10.` then is not a DOI: the tool SHALL say so, and SHALL NOT ask a registry or create an item.

#### Scenario: A DOI is looked up

- **WHEN** a tool gets a DOI in one of these spellings
- **THEN** every registry gets the same whole DOI

##### Example: characters that mean something in an address

- **GIVEN** the DOI `10.1000/a#b?c`, written as `https://doi.org/10.1000/a%23b%3Fc` or `doi:10.1000/a#b?c`
- **WHEN** it is looked up with `academic_lookup_doi`
- **THEN** the paper with the DOI `10.1000/a#b?c` is found, with its number of citations from OpenAlex; and a DOI with a `#` that only Airiti knows is found there

##### Example: label without a DOI

- **GIVEN** the texts `doi:`, `https://doi.org/`, `not a DOI` and an empty one
- **WHEN** an item is to be added with one of them, or one is looked up with `academic_lookup_doi`
- **THEN** the tool says that this is not a DOI, as an error when an item was to be added, and no write request is sent; an import lists such an entry as failed

## MODIFIED Requirements

### Requirement: Nothing is created without a complete check

Before `zotero_create_collection` creates a collection, it SHALL look through all collections of the library on the server for one with the same name at the same place. Before `zotero_create_item` with a DOI, `zotero_add_item_by_doi` or an import creates an item for a DOI, it SHALL look for the DOI in all items of the library on the server: in the field `DOI` and in lines of `extra` that start with `DOI:`, without regard to capital letters, to an address (`doi.org`, `dx.doi.org` or `www.doi.org`) or label in front of the DOI, or to characters that are written with percent signs. When `zotero_add_item_by_doi` or an import gets another DOI for the paper from the registry, it SHALL look for that one too. What is in the trash does not count. The tools SHALL NOT use the quick search of the server for this, because it does not look at DOIs.

When this check cannot be finished, the tool SHALL create nothing and return an error that says so. An import SHALL list a DOI whose check could not be finished as failed, with that error, and SHALL NOT ask the server again for the other DOIs of the list; it lists them as failed too.

The check and the creation are two requests. An item or collection that another client, or another call at the same time, creates between them is not noticed.

An import of DOIs (`dois`, `orcid` or `openalex_orcid`) treats two spellings of one DOI in its list, compared in the same way, as one. In a list of references or a CV, the second one is found on the server, because the first one was created. Unless `skip_existing` is false, it SHALL first leave out what the personal library in the local database has: a reference with a DOI when an item has that DOI, and a reference without one when an item has the same title, without regard to capital letters and to spaces around it. Items in the trash and in group libraries do not count. It SHALL say in its result how many references the local database could not answer.

#### Scenario: The collection exists already

- **WHEN** a collection is to be created
- **THEN** it is created only when there is none with that name at that place

##### Example: on a later page

- **GIVEN** 230 collections, and after them one with the name `Reading`
- **WHEN** a collection `Reading` is to be created
- **THEN** the tool gives the key of the one that exists, and no write request is sent

##### Example: below another collection

- **GIVEN** a collection `Reading` below the collection `Methods`
- **WHEN** `Reading` is to be created below `Methods`, `Reading` at the top, and `Methods` below `Methods`
- **THEN** the first one exists already, and the other two are created

##### Example: collection in the trash

- **GIVEN** a collection `Reading` in the trash
- **WHEN** a collection `Reading` is to be created
- **THEN** it is created

#### Scenario: An item with the DOI exists already

- **WHEN** an item with a DOI is to be created
- **THEN** it is created only when the library has no item with that DOI

##### Example: last of many items

- **GIVEN** 230 items, and after them one with the DOI `10.1000/Abc`
- **WHEN** an item is to be created or added with the DOI `10.1000/abc`, `https://doi.org/10.1000/ABC`, `http://dx.doi.org/10.1000/abc`, `https://www.doi.org/10.1000%2Fabc`, `10.1000%2Fabc` or `doi:10.1000/abc`
- **THEN** the tool gives the key of the one that exists, and no write request is sent

##### Example: other ways to write it

- **GIVEN** a book with the line `DOI: 10.1000/book` in `extra`, and an article whose field `DOI` holds `https://doi.org/10.1000/link`
- **WHEN** items with these two DOIs are to be created
- **THEN** both exist already

##### Example: added after the first check

- **GIVEN** a library of three pages that was read once
- **WHEN** an item is created and is to be created again, and another client adds an item with a DOI that is to be created next
- **THEN** both are found, and each later check reads only what changed

##### Example: gone after the first check

- **GIVEN** three items that were read once, of which one was then deleted, one put in the trash and one given another DOI
- **WHEN** items with the three old DOIs are to be created
- **THEN** they are created, and the new DOI of the third item is found

##### Example: library changes while it is read

- **GIVEN** an item at the start of the second page, and another client that deletes an item of the first page after that page was read
- **WHEN** an item with the same DOI is to be created
- **THEN** the pages are read again and the item is found; when the library changes every time, the tool returns an error and creates nothing

##### Example: import of a list

- **GIVEN** an item that only the server has, and a list with its DOI and another DOI
- **WHEN** the list is imported as DOIs, as references or from a CV
- **THEN** only the item with the other DOI is created, and the result gives the key of the one that exists

##### Example: reference without a DOI

- **GIVEN** three items in the local database whose titles contain the word engines, of which the last one is `On Engines`
- **WHEN** an import looks for `on engines` and for `Engines`
- **THEN** it leaves out the first and not the second; when the database is locked, it says that both could not be checked

##### Example: two DOIs of one paper

- **GIVEN** an item with the DOI `10.1000/old`, and a DOI that the registry gives as `10.1000/old`
- **WHEN** an item is to be added with that other DOI
- **THEN** the tool gives the key of the one that exists, and no write request is sent

##### Example: two checks at the same time

- **GIVEN** two checks that read the changes of the library, of which the one that read an older state ends last
- **WHEN** the next check uses what they found
- **THEN** it uses the newer state

##### Example: one DOI twice in a list

- **GIVEN** a list with `http://dx.doi.org/10.1000/new` and `doi:10.1000/NEW`, and a library without this DOI
- **WHEN** the list is imported
- **THEN** one item is created

##### Example: local copy in the trash or in a group

- **GIVEN** a local database with one item in the trash, one of a group library, and one of the personal library with its DOI in `extra`, and a server without items
- **WHEN** a list with their DOIs is imported, and one with their titles is tried with `dry_run`
- **THEN** the first two are imported, and only the third is already in Zotero

#### Scenario: The check cannot be made

- **WHEN** a part of the check gives no answer
- **THEN** it does not count as "there is none"

##### Example: list of collections

- **GIVEN** a server that answers the request for the collections with an error, not at all, or with a list that is shorter than it says
- **WHEN** a collection is to be created
- **THEN** the tool returns an error that names the collection and says that nothing was created

##### Example: list of items

- **GIVEN** a server that answers the request for the items with an error, not at all, or with a list that is shorter than it says
- **WHEN** an item is to be created or added with a DOI
- **THEN** the tool returns an error that names the DOI and says that nothing was created

##### Example: item that may have the DOI

- **GIVEN** an item with the DOI in the list, which the server then gives an error for
- **WHEN** an item with that DOI is to be created
- **THEN** the tool returns an error and creates nothing

##### Example: local database during an import

- **GIVEN** a local database that is locked, and a list of two references
- **WHEN** the list is imported as DOIs, as references or from a CV with `dry_run`
- **THEN** the result says that 2 references could not be checked and gives the reason

##### Example: server during an import

- **GIVEN** a server that answers the first request for the items with an error, and a list of three DOIs
- **WHEN** the list is imported as DOIs, as references or from a CV
- **THEN** the result lists all three as failed and says that nothing was created for them, and only one request for the items is sent
