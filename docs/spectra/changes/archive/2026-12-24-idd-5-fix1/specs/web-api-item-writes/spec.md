## MODIFIED Requirements

### Requirement: Merging duplicates uses the server's content

The merge action of `zotero_find_duplicates` SHALL read the kept item and every duplicate from the Web API before it writes. It SHALL send the merged tags, collections and filled fields in one write to the kept item. The fields that it fills are `abstractNote`, `DOI`, `url`, `volume`, `issue`, `pages`, `publicationTitle`, `date`, `publisher`, `place`, `ISBN` and `ISSN`, each only when it is empty on the server. It does not carry over other content of a duplicate, such as its authors. Tags SHALL keep their `type`. The duplicates SHALL be deleted only after that write, each with the version number from the time it was read.

#### Scenario: The local database is behind

- **WHEN** the kept item or a duplicate has tags, collections or a value of one of these fields on the server that the local database does not have
- **THEN** the kept item has all these tags and collections afterwards, and each of these fields has the kept item's value or, when that was empty, the value of the first duplicate that has one

##### Example: unsynced content of both items is kept

- **GIVEN** the server has tag `kept-new` (automatic, type 1), collection `BBBB2222` and volume `7` on the kept item, and tag `dup-new` and collection `DDDD4444` on the duplicate, and the local database has none of these and gives the duplicate volume `9`
- **WHEN** the duplicate is merged into the kept item
- **THEN** the kept item has both tags, `kept-new` still has type 1, it has both collections and volume `7`, and the duplicate is deleted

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

## ADDED Requirements

### Requirement: A key that is not a Zotero key is refused

When a tool would put a key of an item or a collection into the address of a Web API request, and that key is not exactly eight characters from `A` to `Z` and `0` to `9`, the tool SHALL return an error and SHALL NOT send that request.

#### Scenario: A key with other characters

- **WHEN** a tool that changes an item or a collection gets such a key
- **THEN** it returns an error and writes nothing

##### Example: kept item under another spelling

- **GIVEN** the items `KEEP0001` and `DUPL0001`
- **WHEN** they are merged with `keep_key` `KEEP0001` and `delete_keys` `DUPL0001` and `KEEP0001?`
- **THEN** the tool returns an error and no write request is sent

##### Example: every tool that takes a key

- **GIVEN** the item `ITEM0001`
- **WHEN** `zotero_delete_item`, `zotero_set_in_my_publications`, `zotero_add_to_collection` or `zotero_delete_collection` gets the key `ITEM0001?`
- **THEN** the tool returns an error with the words "not a Zotero key" and no write request is sent

### Requirement: A refusal of the server is reported

When the server answers the change or the deletion of an item or a collection with 412, the tool SHALL report a version conflict. When the server refuses to give an item that a tool reads before it writes, the tool SHALL report the HTTP status and the key of the item, and SHALL NOT write to that item.

#### Scenario: The server refuses a request

- **WHEN** the server refuses such a request
- **THEN** the tool reports why, and what the server has stays as it is

##### Example: collection changes before it is deleted

- **GIVEN** another client changes the collection `COLL0001` after the tool read its version
- **WHEN** `zotero_delete_collection` sends its request
- **THEN** the tool returns an error with the words "Version conflict" and the collection still exists

##### Example: item that the server does not have

- **GIVEN** the server has no item `ITEM0001`
- **WHEN** `zotero_delete_item`, `zotero_set_in_my_publications` or `zotero_add_to_collection` gets this key
- **THEN** the tool returns an error with `404` and `ITEM0001`, and no write request is sent

### Requirement: The library offers no write of a caller's list

The Web API client of the library SHALL NOT have the functions `addItemToCollection` and `updateTags`, which replaced an item's collections or tags with a list from the caller. `DuplicateDetector.computeMerge` SHALL take items that were read from the server, not items of the local database.

#### Scenario: A program that uses the library

- **WHEN** a program wants to add to such a list
- **THEN** it has to read the item with `getItem` and write with `patchItem`

##### Example: no function for a caller's list

- **GIVEN** the source of the Web API client
- **WHEN** it is searched for the functions `addItemToCollection` and `updateTags`
- **THEN** it has neither, and `computeMerge` accepts `ZoteroServerItem` values
