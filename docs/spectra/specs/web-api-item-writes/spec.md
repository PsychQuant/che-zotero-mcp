# web-api-item-writes Specification

## Purpose

How the tools change an item that already exists in a Zotero library, so that a write never removes or overwrites something that the local database has not synced yet.

## Requirements

### Requirement: Adding to a collection keeps the other collections

`zotero_add_to_collection` SHALL take the item's current collections from the Web API response that also gives the version number it writes with. It SHALL send those collections and the new one. When the item is in the collection already, it SHALL write nothing and say so.

#### Scenario: The local database is behind

- **WHEN** the server has collections for the item that the local database does not have
- **THEN** the item is in all of them and in the new one afterwards

##### Example: unsynced collection is kept

- **GIVEN** the local database has the item in `AAAA1111`, and the server has it in `AAAA1111` and `BBBB2222`
- **WHEN** the item is added to `CCCC3333`
- **THEN** the server has it in `AAAA1111`, `BBBB2222` and `CCCC3333`

##### Example: already in the collection

- **GIVEN** the server has the item in `AAAA1111`
- **WHEN** the item is added to `AAAA1111`
- **THEN** no write request is sent

---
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

---
### Requirement: Content without a readable list is not written

When the Web API response for the item has no collection list, the tool SHALL return an error and SHALL NOT treat the list as empty.

#### Scenario: A child item

- **WHEN** the item is an attachment below another item, for which the Web API gives no collections
- **THEN** the tool returns an error and sends no write request

##### Example: attachment has no collection list

- **GIVEN** an attachment whose response has no `collections`
- **WHEN** it is added to `CCCC3333`
- **THEN** the tool returns an error and no write request is sent

---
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

---
### Requirement: Title normalization does not overwrite a newer title

With `dry_run=false`, `zotero_normalize_titles` SHALL read the title and the version number in one Web API response. When that title differs from the local title that the new one was computed from, it SHALL leave the item as it is and report it as failed.

#### Scenario: The title was changed elsewhere

- **WHEN** the server's title differs from the local title
- **THEN** the title on the server stays as it is

##### Example: newer title is kept

- **GIVEN** the local title is `The Effect Of Sleep On Memory` and the server's title is `Sleep and memory: a review`
- **WHEN** titles are normalized with `dry_run=false`
- **THEN** the server's title is still `Sleep and memory: a review` and the result names the item as failed

---
### Requirement: A merge never deletes the item that it keeps

When `keep_key` is also one of `delete_keys`, the merge action of `zotero_find_duplicates` SHALL return an error and SHALL NOT write anything.

#### Scenario: The kept item is listed for deletion

- **WHEN** `delete_keys` contains `keep_key`
- **THEN** the tool returns an error and every item still exists

##### Example: kept key among the keys to delete

- **GIVEN** the items `KEEP0001` and `DUPL0001`
- **WHEN** they are merged with `keep_key` `KEEP0001` and `delete_keys` `DUPL0001` and `KEEP0001`
- **THEN** the tool returns an error and no write request is sent

---
### Requirement: A merge refuses items that it cannot carry over

The merge action of `zotero_find_duplicates` SHALL return an error, and SHALL NOT write anything, when the kept item or a duplicate cannot be read from the Web API, is an attachment, a note or an annotation, or comes without a list of tags or a list of collections.

#### Scenario: An item that a merge cannot carry over

- **WHEN** one of the items is of such a kind
- **THEN** the tool returns an error and every item still exists

##### Example: attachment, note or annotation

- **GIVEN** a duplicate that is an attachment, a note or an annotation
- **WHEN** it is merged into a journal article
- **THEN** the tool returns an error and no write request is sent

##### Example: duplicate without a tag list

- **GIVEN** a duplicate whose response has no `tags`
- **WHEN** it is merged into a journal article
- **THEN** the tool returns an error and no write request is sent

##### Example: duplicate that the server does not have

- **GIVEN** a duplicate that exists in the local database only
- **WHEN** it is merged into a journal article
- **THEN** the tool returns an error and no write request is sent

---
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

---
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

---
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
