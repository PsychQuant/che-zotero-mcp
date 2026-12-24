## MODIFIED Requirements

### Requirement: A changed item is never overwritten

When the item changed on the server after the tool read it, the write SHALL fail, the server's content SHALL stay as it is, and the tool SHALL say that another client changed the item and that this write was not made. It says so in an error, with two exceptions, which go into the list of failures in its result while the tool continues with the other items: a title that `zotero_normalize_titles` changes, and a duplicate that a merge deletes.

#### Scenario: Another client writes in between

- **WHEN** the server answers a write with 412
- **THEN** the tool reports a version conflict

##### Example: conflict while adding to a collection

- **GIVEN** another client adds the item to `BBBB2222` after the tool read the item
- **WHEN** the tool sends its write
- **THEN** the tool returns an error with the words "Version conflict", and the server has the item in `AAAA1111` and `BBBB2222`

##### Example: conflict while normalizing a title

- **GIVEN** another client changes the title to `Sleep and memory` after the tool read the item
- **WHEN** `zotero_normalize_titles` sends its write with `dry_run=false`
- **THEN** the title on the server is `Sleep and memory`, and the result names the item as failed with the words "Version conflict"

### Requirement: Merging duplicates uses the server's content

The merge action of `zotero_find_duplicates` SHALL read the kept item and every duplicate from the Web API before it writes. It SHALL send the merged tags, collections and filled fields in one write to the kept item. The fields that it fills are `abstractNote`, `DOI`, `url`, `volume`, `issue`, `pages`, `publicationTitle`, `date`, `publisher`, `place`, `ISBN` and `ISSN`, each only when it is empty on the server. It does not carry over other content of a duplicate, such as its authors. Tags SHALL keep their `type`; a tag that several of the items have SHALL stay as the kept item has it or, when the kept item does not have it, as the first duplicate has it. The duplicates SHALL be deleted only after that write, each with the version number from the time it was read.

#### Scenario: The local database is behind

- **WHEN** the kept item or a duplicate has tags, collections or a value of one of these fields on the server that the local database does not have
- **THEN** the kept item has all these tags and collections afterwards, and each of these fields has the kept item's value or, when that was empty, the value of the first duplicate that has one

##### Example: unsynced content of both items is kept

- **GIVEN** the server has tag `kept-new` (automatic, type 1), collection `BBBB2222` and volume `7` on the kept item, and tag `dup-new` and collection `DDDD4444` on the duplicate, and the local database has none of these and gives the duplicate volume `9`; both items also have the tag `shared`, which a person added to the kept item and which is automatic on the duplicate
- **WHEN** the duplicate is merged into the kept item
- **THEN** the kept item has all three tags, `shared` is still a tag that a person added, `kept-new` still has type 1, it has both collections and volume `7`, and the duplicate is deleted

#### Scenario: An item changes during the merge

- **WHEN** an item changes on the server after the merge read it
- **THEN** that item is not overwritten and not deleted

##### Example: kept item changes

- **GIVEN** another client changes the kept item after the merge read it
- **WHEN** the merge sends its write
- **THEN** the tool returns an error and the duplicate still exists

##### Example: duplicate changes

- **GIVEN** another client changes the duplicate after the merge read it
- **WHEN** the merge deletes the duplicate
- **THEN** the duplicate still exists and the result lists a delete error for it

### Requirement: The library offers no write of a caller's list

The public interface of the library SHALL NOT have the functions `ZoteroWebAPI.addItemToCollection`, `ZoteroWebAPI.updateTags` and `DuplicateDetector.computeMerge`, which took an item's collections or tags from the caller. `ZoteroWebAPI.getItem` SHALL give an item's content together with its version number, for a write with `patchItem`. A function of `ZoteroWebAPI` that takes the key of an existing item or collection for the address of its request SHALL throw an error for something that is not a Zotero key, before it sends a request.

#### Scenario: A program that uses the library

- **WHEN** a program wants to add to such a list
- **THEN** it has to read the item with `getItem` and write with `patchItem`

##### Example: no function for a caller's list

- **GIVEN** the source of the library
- **WHEN** it is searched for public functions with the names `addItemToCollection`, `updateTags` and `computeMerge`
- **THEN** there is none

##### Example: functions that take a key

- **GIVEN** the item `ITEM0001`
- **WHEN** `getItem`, `getItemVersion`, `getCollectionVersion`, `patchItem`, `deleteItem`, `deleteCollection` or `setInPublications` gets the key `ITEM0001?`
- **THEN** it throws an error with the words "not a Zotero key" and no write request is sent
