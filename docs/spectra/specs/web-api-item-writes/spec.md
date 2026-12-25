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

When the item changed on the server after the tool read it, the write SHALL fail, the server's content SHALL stay as it is, and the tool SHALL say that another client changed the item and that this write was not made. It says so in an error, with one exception, which goes into the list of failures in its result while the tool continues with the other items: a title that `zotero_normalize_titles` changes.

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

The merge action of `zotero_find_duplicates` SHALL read the kept item and every duplicate from the Web API before it writes. It SHALL send everything that it changes on the kept item, such as tags, collections and filled fields, in one write. A field, the creators included, is filled only when it is empty on the server. Tags SHALL keep their `type`; a tag that several of the items have SHALL stay as the kept item has it or, when the kept item does not have it, as the first duplicate has it. The duplicates SHALL be deleted only after that write, and only when their content is still what the merge read.

#### Scenario: The local database is behind

- **WHEN** the kept item or a duplicate has tags, collections or a value of a field on the server that the local database does not have
- **THEN** the kept item has all these tags and collections afterwards, and each field that its item type has holds the kept item's value or, when that was empty, the value of the first duplicate that has one; `extra`, the relations, `inPublications` and the fields that `drop_fields` names follow the requirement "A merge loses no content without a word"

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
- **WHEN** the merge comes to the deletion
- **THEN** the tool returns an error with the words "Version conflict" and the key of the duplicate, and the duplicate still exists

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

The merge action of `zotero_find_duplicates` SHALL return an error, and SHALL NOT write anything, when the kept item or a duplicate cannot be read from the Web API, is an attachment, a note or an annotation, comes without a list of tags or a list of collections, or has relations that the merge has to compare and cannot read. It SHALL do the same when the kept item is in the trash, when the server does not give a complete list of the child items of a duplicate, when `delete_keys` has more than 50 different keys, and, in the personal library, when the server does not say that the API key has access to notes. The server names `deleted` only for an item in the trash: without the name, or with false or `0`, the item is not there, and any other answer SHALL count as being there.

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

##### Example: key without access to notes

- **GIVEN** a duplicate with a note, and an API key that may write but has no access to notes, so that no answer of the server mentions the note
- **WHEN** the duplicate is merged
- **THEN** the tool returns an error that names the missing access to notes, and no write request is sent

##### Example: kept item in the trash

- **GIVEN** the kept item is in the trash
- **WHEN** a duplicate is merged into it
- **THEN** the tool returns an error that says so and no write request is sent

##### Example: answer about the trash that is not clear

- **GIVEN** a kept item with `deleted` `"yes"`, `null`, true, `7` or a list
- **WHEN** a duplicate is merged into it
- **THEN** the tool returns an error that says so and no write request is sent; with false or `0` the merge is done

##### Example: incomplete list of child items

- **GIVEN** the server says that a duplicate has three child items and lists two, or does not give the list
- **WHEN** the duplicate is merged
- **THEN** the tool returns an error and no write request is sent

##### Example: more than 50 duplicates

- **GIVEN** 51 duplicates
- **WHEN** they are merged in one call
- **THEN** the tool returns an error that names the limit and no write request is sent

##### Example: unreadable relations

- **GIVEN** a duplicate whose `relations` are a text, or name an address that is not a text; or a kept item with such relations, and a duplicate with other ones
- **WHEN** they are merged
- **THEN** the tool returns an error that names the item and no write request is sent; a duplicate without relations is merged into such a kept item, whose relations stay as they are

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

---
### Requirement: A merge keeps the child items

The merge action of `zotero_find_duplicates` SHALL read every attachment and note below each duplicate from the Web API, those in the trash too, before it writes. It SHALL move each of them below the kept item before it deletes a duplicate. A moved item stays the same item: its key, its file, its annotations, its text and whether it is in the trash do not change. The merge does not compare files or notes, so the kept item can have the same file twice afterwards. The result SHALL name the moved items.

#### Scenario: A duplicate has child items

- **WHEN** a duplicate that has attachments or notes is merged
- **THEN** all of them are below the kept item afterwards, and the duplicate is deleted

##### Example: file, annotation and note

- **GIVEN** `KEEP0001` with the file `KEEPFILE`, and `DUPL0001` with the file `FILE0001`, which has the annotation `ANNO0001`, and the note `NOTE0001`
- **WHEN** `DUPL0001` is merged into `KEEP0001`
- **THEN** `KEEPFILE`, `FILE0001` and `NOTE0001` are below `KEEP0001`, `ANNO0001` is below `FILE0001`, the note has its text, and `DUPL0001` is deleted

##### Example: child item in the trash

- **GIVEN** a note below the duplicate that is in the trash
- **WHEN** the duplicate is merged
- **THEN** the note is below the kept item and still in the trash

##### Example: more child items than one answer lists

- **GIVEN** a duplicate with 152 child items, of which the server gives at most 100 in one answer
- **WHEN** the duplicate is merged
- **THEN** all 152 are below the kept item

##### Example: two duplicates, one of them named twice

- **GIVEN** two duplicates that both have child items
- **WHEN** they are merged with one of the keys twice in `delete_keys`
- **THEN** all child items are below the kept item, and one request deletes both duplicates

---
### Requirement: A merge that cannot finish deletes nothing

The merge SHALL write in this order: the kept item, each child item, the deletion of all duplicates in one request. The server gives an item a new version number when another item gets a relation to it. So when the merge writes a relation to a child item, it SHALL read that child item again before it moves it, and SHALL stop when anything but its relations is different from the first read. When a step fails, or the server gives no answer, the merge SHALL stop and SHALL NOT start another write. It SHALL return an error that names the step and the cause, what was written to the kept item, the child items that were moved and those that are not confirmed as moved. The error SHALL say that nothing was deleted, except when the deletion itself got no clear answer: then it SHALL say that it is not known whether the duplicates were deleted. A clear answer is a refusal with a status from 400 to 499. The error SHALL say that the same merge can be run again when the cause is gone or, after a deletion without a clear answer, that the merge is complete when the duplicates are gone and has to be run again when they are still there. A merge that stops before it sent any write SHALL return an error that says that nothing was changed.

#### Scenario: A step of a merge fails

- **WHEN** a request of a merge fails or gets no answer
- **THEN** the merge stops there, and every item that existed before still exists unless the request that got no clear answer was the deletion

##### Example: read before the first write

- **GIVEN** the server answers the read of the kept item, of a duplicate, of its child items or of the permissions of the API key with 500, or the connection ends without an answer
- **WHEN** a duplicate is merged
- **THEN** the tool returns an error with the words "Nothing was changed", and no write request is sent

##### Example: missing parameter

- **GIVEN** a merge without `keep_key` or without `delete_keys`
- **WHEN** it is called
- **THEN** the tool returns an error with the name of the parameter and the words "Nothing was changed", and no write request is sent

##### Example: write to the kept item

- **GIVEN** the server answers the write to the kept item with 500 or 403, or the connection ends without an answer
- **WHEN** a duplicate with child items is merged
- **THEN** the tool returns an error, no other write request is sent, and the child items are still below the duplicate

##### Example: move of a child item

- **GIVEN** the file `FILE0001` was moved, and the move of the note `NOTE0001` fails or gets no answer
- **WHEN** the merge goes on
- **THEN** the tool returns an error that lists `FILE0001` as moved and `NOTE0001` as not confirmed, no deletion is sent, and all items exist

##### Example: child item changes before it is moved

- **GIVEN** another client changes the text of a note after the merge read it
- **WHEN** the merge moves the note
- **THEN** the tool returns an error with the words "Version conflict", the note has the newer text, and nothing is deleted

##### Example: the last look at the items

- **GIVEN** all child items were moved
- **WHEN** one of the reads before the deletion fails or gets no answer
- **THEN** the tool returns an error and no deletion is sent

##### Example: the same merge again

- **GIVEN** a merge that stopped when the move of a note failed or got no answer
- **WHEN** the same merge is run again
- **THEN** all child items are below the kept item and the duplicate is deleted

##### Example: deletion without an answer

- **GIVEN** all child items were moved
- **WHEN** the deletion gets no answer, or 502
- **THEN** the tool returns an error that says that it is not known whether the server deleted the duplicates and that the merge is complete if they are gone, and all child items are below the kept item

##### Example: deletion that the server refuses

- **GIVEN** all child items were moved
- **WHEN** the server answers the deletion with 403
- **THEN** the tool returns an error with `403` that says that nothing was deleted, and all items exist

---
### Requirement: A change during a merge stops the deletion

After the last move and before the deletion, the merge SHALL read the child items of every duplicate, every duplicate and the kept item again. It SHALL delete only when no duplicate has a child item, every duplicate has the content that the merge read first, and the kept item is not in the trash and has everything that the merge carries over. Having it means that, compared with the kept item as it is then, no duplicate has a value that the merge would still add or that has no place, nor another value, or one of a field that `drop_fields` names, that the merge did not find to be lost at its first read; a value that another client replaced is lost in the same way as one that it removed. Spaces around a text are not a difference, because the server does not store them. The deletion SHALL carry the version number that the library had at the first of these reads, so that the server refuses it when anything in the library changed since then.

#### Scenario: The library changes during a merge

- **WHEN** another client adds, changes or deletes something that the merge depends on
- **THEN** the tool returns an error and nothing is deleted by the merge

##### Example: new child item after the first look

- **GIVEN** another client adds the note `NOTE0002` below the duplicate while the merge moves the other child items
- **WHEN** the merge comes to the deletion
- **THEN** the tool returns an error that names `NOTE0002`, and no item is deleted

##### Example: new child item after the last look

- **GIVEN** another client adds a note below the duplicate right after one of the reads before the deletion
- **WHEN** the merge sends the deletion
- **THEN** the tool returns an error with the words "Version conflict", and no item is deleted

##### Example: new child item below a duplicate that was checked

- **GIVEN** two duplicates, and another client adds a note below the first one after the merge saw that it has no child items, and before it looks at the second one
- **WHEN** the merge sends the deletion
- **THEN** the tool returns an error with the words "Version conflict", and no item is deleted

##### Example: kept item is deleted, trashed or loses what it got

- **GIVEN** another client deletes the kept item, puts it in the trash, or removes a tag, a collection or a field that the merge added
- **WHEN** the merge comes to the deletion
- **THEN** the tool returns an error, no deletion is sent, and the duplicate still exists

##### Example: one of two duplicates changes

- **GIVEN** two duplicates, and another client changes the title of the second one during the merge
- **WHEN** the merge comes to the deletion
- **THEN** the tool returns an error that names the second duplicate, and both still exist

---
### Requirement: A read never takes an answer from a cache

Every read that `ZoteroWebAPI` makes with the API key of the server SHALL ask the server and SHALL NOT accept an answer from a local cache, because a write or a deletion is based on what a read says.

#### Scenario: A read before a write

- **WHEN** a tool reads from the Web API
- **THEN** the request does not allow an answer from a cache

##### Example: seven tools that write

- **GIVEN** an item and a collection
- **WHEN** `zotero_add_to_collection`, `zotero_set_in_my_publications`, `zotero_delete_item`, `zotero_delete_collection`, `zotero_create_collection`, `zotero_normalize_titles` or the merge action of `zotero_find_duplicates` reads before it writes
- **THEN** none of its reads accepts an answer from a cache

---
### Requirement: A merge waits for changes that Zotero has not synced

The merge SHALL look in the databases that the Zotero app on this computer uses, in the library of the merge, for changes which Zotero has not sent to the server yet: to attachments and notes directly below each duplicate, and to the kept item, where putting it in the trash and deleting it for good count too. It SHALL look before the first write and again right before the deletion. When there is such a change, or a database cannot be read, the merge SHALL stop with an error that names the items or the reason, and SHALL NOT delete anything. The description of the tool and this error SHALL say to let Zotero sync first, then quit Zotero, and then merge. A child item that is synced SHALL NOT stop the merge, wherever the local database has it.

The databases are those in the data folders that the settings of the Zotero profiles name, each profile that was ever started. When there is no such profile, or the list of the profiles, the folder of one or its settings cannot be read, or the settings do not name the folder, or its database is not there, it is not certain what Zotero has. The merge SHALL then stop with an error that says which of these it is and what to do about it. A database that no profile uses SHALL NOT stop it.

#### Scenario: The Zotero app has child items that the server does not know

- **WHEN** Zotero has not synced an attachment or a note below a duplicate
- **THEN** the duplicate still exists, so that the next sync does not delete that child item

##### Example: new note that is not synced yet

- **GIVEN** the note `LOCAL001` below the duplicate is only in the local database
- **WHEN** the duplicate is merged
- **THEN** the tool returns an error that names `LOCAL001` and says to sync Zotero and then quit it, and no write request is sent

##### Example: new note during the merge

- **GIVEN** a person adds an attachment below the duplicate in the Zotero app while the merge moves the other child items
- **WHEN** the merge comes to the deletion
- **THEN** the tool returns an error that names the attachment, and no item is deleted

##### Example: move that the Zotero app has not seen yet

- **GIVEN** a note that is below the kept item on the server and still below the duplicate in the local database, where it is marked as synced
- **WHEN** the duplicate is merged
- **THEN** the merge is completed

##### Example: database that cannot be read

- **GIVEN** the Zotero app has locked its database
- **WHEN** a duplicate is merged
- **THEN** the tool returns an error that says so and what to do, and no write request is sent

##### Example: same key in another library

- **GIVEN** the personal library and a group library both have an item with the key of the duplicate, each with an unsynced note
- **WHEN** the unsynced child items are looked up for one of the libraries
- **THEN** the answer has the note of that library only

##### Example: database that is locked after a first query

- **GIVEN** a connection to the database that already answered a query, and then the Zotero app locks the database
- **WHEN** the unsynced changes are looked up again
- **THEN** the lookup is an error that says that the database is locked, not an empty answer

##### Example: description of the tool

- **GIVEN** the description of `zotero_find_duplicates`
- **WHEN** it is read
- **THEN** it says to let Zotero sync and then quit it before a merge

#### Scenario: Zotero keeps its data in another folder

- **WHEN** the data folder in the settings of Zotero is not the standard folder `~/Zotero`
- **THEN** the merge looks in the database that Zotero uses

##### Example: old database in the standard folder

- **GIVEN** a database in the standard folder without unsynced items, and the settings of Zotero name another folder, where the note `LOCAL001` below the duplicate is not synced
- **WHEN** the duplicate is merged
- **THEN** the tool returns an error that names `LOCAL001`, and no write request is sent

##### Example: several profiles

- **GIVEN** three profiles: one without unsynced items, one that was never started, and one with an unsynced note `LOCAL001` below the duplicate
- **WHEN** the duplicate is merged
- **THEN** the tool returns an error that names `LOCAL001`, and no write request is sent

##### Example: database that no profile uses

- **GIVEN** a database in the standard folder in which nothing is synced, and the settings of Zotero name another folder, where everything is synced
- **WHEN** the duplicate is merged
- **THEN** the merge is completed

##### Example: folder that is not certain

- **GIVEN** no list of profiles, no profile that was ever started, a profile in the list without a path, a profile whose folder is gone, settings that cannot be read or that do not name a full path of a data folder in use, or a data folder without a database
- **WHEN** a duplicate is merged
- **THEN** the tool returns an error that says which of them it is and, when it is about one profile, says how to remove that profile and names its folder if the list has one, and no write request is sent

#### Scenario: The kept item has changes that the server does not know

- **WHEN** Zotero has not synced a change to the kept item
- **THEN** the duplicate still exists, so that nothing is lost when the kept item disappears

##### Example: kept item in the trash of this computer

- **GIVEN** a person put the kept item in the trash in the Zotero app, and it is not synced yet
- **WHEN** a duplicate is merged into it
- **THEN** the tool returns an error that names the kept item, and no write request is sent

##### Example: kept item deleted on this computer

- **GIVEN** a person deleted the kept item for good in the Zotero app, and it is not synced yet
- **WHEN** a duplicate is merged into it
- **THEN** the tool returns an error that names the kept item, and no write request is sent

##### Example: change during the merge

- **GIVEN** a person puts the kept item in the trash or deletes it in the Zotero app while the merge moves the child items
- **WHEN** the merge comes to the deletion
- **THEN** the tool returns an error that names the kept item and says that nothing was deleted, and the duplicate still exists

##### Example: same key somewhere else

- **GIVEN** an item with the key of the kept item in a group library with unsynced changes, and a deleted collection with that key
- **WHEN** a duplicate is merged in the personal library
- **THEN** the merge is completed

---
### Requirement: A merge loses no content without a word

The merge action of `zotero_find_duplicates` SHALL look at everything that the server gives for a duplicate, except what identifies the item and where it is: its key, version, item type, dates of adding and changing, whether it is in the trash, and its parent. Each value SHALL end in one of these ways:

- The kept item gets it when the kept item has nothing there: every field, the creators and the relations. Of several duplicates, the first one that has a value gives it.
- The kept item has the same value already.
- The kept item has another value. That one stays, and the result SHALL list the whole value of the duplicate with its key. `inPublications` is always of this kind: the merge puts nothing into My Publications, so the result lists it for a duplicate that is there when the kept item is not. Lines of a value, of the title and of a tag after the first SHALL be indented, so that the content of an item does not look like a line of the report.
- The caller names the field in the parameter `drop_fields`. The kept item does not get it, and the result SHALL list the value.
- The kept item cannot have the field, because the server does not give this field for its item type, or cannot have the creators, because one of them has a creator type that the server does not name for its item type. The merge SHALL then stop before its first write, with an error that lists each such value and the names that `drop_fields` needs. It SHALL also list every other value of the duplicates that the merge with these names loses: `drop_fields` leaves a field out for every duplicate, so this includes a value that the kept item could have had. When the item types differ, the merge SHALL ask the server which creator types the kept item can have, and SHALL stop before its first write when it gets no answer: the server stores an `author` as another creator type where there are no authors.

Two fields hold several values. A line of `extra` that the kept item does not have SHALL be added below its own lines, except when it is of the form `Label: value` and the kept item has that label with another value: that line is listed as another value. A related item that the kept item does not have SHALL be added to its relations, except the items of the merge itself.

The optional parameter `drop_fields` names fields whose values are not taken over. The merge SHALL leave them out and list their values in the result. When `drop_fields` is not a list of names, or a name is not a field of a duplicate, the merge SHALL return an error and SHALL NOT write anything. Tags and collections can be named too: `tags`, `collections`.

When the server refuses the write to the kept item as not valid (status 400), the error SHALL name the fields of the write other than tags and collections, SHALL list every value of the duplicates that the merge loses when `drop_fields` names all of these fields, and SHALL say that `drop_fields` leaves the field of every duplicate out. When the write has only tags and collections, the error SHALL NOT propose `drop_fields`.

When the deletion gets no clear answer, the error SHALL list the same values as the result would.

#### Scenario: The kept item lacks something

- **WHEN** a duplicate has a value where the kept item has nothing
- **THEN** the kept item has it before the duplicate is deleted

##### Example: authors, extra, language and relations

- **GIVEN** `KEEP0001` with only a date, and `DUPL0001` with two creators, `extra`, a language, a short title and a related item
- **WHEN** `DUPL0001` is merged into `KEEP0001`
- **THEN** `KEEP0001` has all of these and its own date, the result names the fields, and one request wrote them

##### Example: first duplicate that has a value

- **GIVEN** two duplicates with the languages `en` and `de`, and a kept item without a language
- **WHEN** both are merged
- **THEN** the kept item has `en`, and the result lists `de` with the key of the second duplicate

##### Example: kept item loses it again

- **GIVEN** another client removes the creators from the kept item right after the merge wrote them
- **WHEN** the merge comes to the deletion
- **THEN** the tool returns an error, no deletion is sent, and the duplicate still exists

##### Example: text with spaces around it

- **GIVEN** a duplicate with the language ` en ` and the date `1843 `, and a kept item with the date `1843`
- **WHEN** it is merged
- **THEN** the kept item has the language `en`, which is how the server stores it, and the duplicate is deleted

#### Scenario: A duplicate has another value

- **WHEN** both items have a value for a field, and they differ
- **THEN** the kept item's value stays and the caller can read the other one

##### Example: result lists it

- **GIVEN** a duplicate with one more creator, another date and another abstract than the kept item, and the same title and language
- **WHEN** it is merged
- **THEN** the kept item is as it was, and the result lists the duplicate's creators, date and whole abstract, and neither title nor language

##### Example: title and tags of several lines

- **GIVEN** two items whose title has a second line `Deleted 7 duplicate(s)`, and a tag of the duplicate with a similar second line
- **WHEN** they are merged
- **THEN** only one line of the result starts with `Deleted`, the one about the deletion

##### Example: unclear deletion after a copy

- **GIVEN** a duplicate with another date, and a deletion that gets no answer
- **WHEN** it is merged
- **THEN** the error lists that date

##### Example: kept item gets another value during the merge

- **GIVEN** a value that the merge wrote to the kept item (a language, the creators, a line of `extra`) or that both items had from the start (a date, or a language that `drop_fields` names), and another client that replaces it on the kept item during the merge
- **WHEN** the merge comes to the deletion
- **THEN** the tool returns an error that names the kept item, and the duplicate still exists

##### Example: kept item gets another type during the merge

- **GIVEN** two journal articles with the same ISSN, and another client that turns the kept one into a conference paper, which has no ISSN
- **WHEN** the merge comes to the deletion
- **THEN** the tool returns an error, and the duplicate still exists

#### Scenario: Both items have extra or relations

- **WHEN** both items have lines of `extra` or related items
- **THEN** the kept item has its own first and then the ones it did not have

##### Example: lines of extra

- **GIVEN** a kept item with `Citation Key: lovelace`, an address and a note, and a duplicate with `Citation Key: ada1843`, `PMID: 1`, another note, two lines with the label `tex.note` and another address
- **WHEN** it is merged
- **THEN** the kept item has its own lines unchanged and then every line of the duplicate except the citation key, which the result lists

##### Example: relations

- **GIVEN** duplicates that are related to the kept item, to each other, to an item that the kept item is related to, and to two other items
- **WHEN** they are merged
- **THEN** the kept item has its own relations and the two other items, and none to an item of the merge

##### Example: relation to a note of a duplicate

- **GIVEN** two duplicates, and the first one is related to a note below the second one
- **WHEN** they are merged
- **THEN** the kept item has the note and the relation to it, and the duplicates are deleted; when another client changes the text of the note after the write to the kept item, or the note cannot be read again, the tool returns an error and the note is still below the duplicate

#### Scenario: The kept item cannot have a field

- **WHEN** a duplicate has a value for a field that the kept item cannot have
- **THEN** nothing is written until the caller names that field in `drop_fields`

##### Example: another type of item

- **GIVEN** a journal article to keep, and a conference paper with `proceedingsTitle`, `ISBN` and a language
- **WHEN** it is merged
- **THEN** the tool returns an error that lists `proceedingsTitle` and `ISBN` with their values and not the language, and no write request is sent

##### Example: caller leaves the fields out

- **GIVEN** the same items
- **WHEN** they are merged with `drop_fields` `ISBN` and `proceedingsTitle`
- **THEN** the kept item gets the language, the duplicate is deleted, and the result lists the two values

##### Example: only some of the fields are named

- **GIVEN** the same items
- **WHEN** they are merged with `drop_fields` `ISBN`
- **THEN** the tool returns an error that lists `proceedingsTitle`, and no write request is sent

##### Example: creator type

- **GIVEN** a journal article without creators to keep and a conference paper with a series editor, or a presentation without creators to keep and a journal article with an author
- **WHEN** it is merged
- **THEN** the tool returns an error with the name and the creator type of the person, the creator types that the kept item can have and the name `drop_fields`, and no write request is sent; with `drop_fields` `creators` the merge is done and the result lists the person

##### Example: creators of another duplicate

- **GIVEN** a presentation without creators but with a date to keep, a journal article with an author and another date, and a second one with a contributor and a language
- **WHEN** they are merged
- **THEN** the tool returns an error that lists the author, and separately the contributor of the second article and the date of the first one as also lost with `drop_fields` `creators`, and no write request is sent; the merge with `drop_fields` `creators` loses these three values and no other one

##### Example: creators that it can have

- **GIVEN** a presentation without creators to keep, and a journal article with a contributor
- **WHEN** it is merged
- **THEN** the kept item has the contributor; when the server does not answer which creator types a presentation can have, the tool returns an error and no write request is sent

##### Example: refused write

- **GIVEN** two duplicates with the languages `en` and `de`, the first one also with a line of `extra` and a related item that the kept item does not have, and a server that refuses the write to the kept item with status 400
- **WHEN** they are merged
- **THEN** the error lists both languages, the `extra` and the related item with the keys of the duplicates and names `drop_fields`, it does not say that the kept item has a value of its own, and nothing is deleted; when the write had only a tag, the error does not name `drop_fields`

##### Example: tags and collections that are left out

- **GIVEN** two duplicates with tags that the kept item does not have, the first one also with a tag and a collection that it has, another collection and a language
- **WHEN** they are merged with `drop_fields` `tags` and `collections`
- **THEN** the kept item has its own tags and collections and the language, and the result lists the tags and the collection that it did not get with the keys of the duplicates

##### Example: name that no duplicate has

- **GIVEN** two journal articles
- **WHEN** they are merged with `drop_fields` `isbn`, `key`, `version` or `itemType`, or with a number in the list
- **THEN** the tool returns an error, and no write request is sent

---
### Requirement: Nothing is created without a complete check

Before `zotero_create_collection` creates a collection, it SHALL look through all collections of the library on the server for one with the same name at the same place. Before `zotero_create_item` with a DOI, `zotero_add_item_by_doi` or an import creates an item for a DOI, it SHALL look for the DOI in all items of the library on the server: in the field `DOI` and in lines of `extra` that start with `DOI:`, without regard to capital letters, to an address (`doi.org`, `dx.doi.org` or `www.doi.org`) or label in front of the DOI, or to characters that are written with percent signs. A text that does not start with `10.` or, as a short DOI does, with `10/` after that is not a DOI, and is not compared with anything. The check does not change the text with which the tools ask the registries, such as doi.org, for the details of a DOI. When `zotero_add_item_by_doi` or an import gets another DOI for the paper from the registry, it SHALL look for that one too. What is in the trash does not count. The tools SHALL NOT use the quick search of the server for this, because it does not look at DOIs.

When this check cannot be finished, the tool SHALL create nothing and return an error that says so. An import SHALL list a DOI whose check could not be finished as failed, with that error, and SHALL NOT ask the server again for the other DOIs of the list; it lists them as failed too.

The check and the creation are two requests. An item or collection that another client, or another call at the same time, creates between them is not noticed.

When the list of an import has one DOI in two spellings, the second one is found on the server, because the first one was created. Unless `skip_existing` is false, an import SHALL first leave out what the personal library in the local database has: a reference with a DOI when an item has that DOI, and a reference without one when an item has the same title, without regard to capital letters and to spaces around it. Items in the trash and in group libraries do not count. The result for a list of references or a CV SHALL name each reference that is left out in this way. An import SHALL say in its result how many references the local database could not answer.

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
- **THEN** it leaves out the first and names it, and does not leave out the second; when the database is locked, it says that both could not be checked

##### Example: two DOIs of one paper

- **GIVEN** an item with the DOI `10.1000/old`, and a DOI that the registry gives as `10.1000/old`
- **WHEN** an item is to be added with that other DOI
- **THEN** the tool gives the key of the one that exists, and no write request is sent

##### Example: short DOI

- **GIVEN** an item whose field `DOI` holds the short DOI `10/Abc`, and another short DOI that the registry gives as `10.1000/new`
- **WHEN** an item is to be created with `https://doi.org/10/abc`, one is to be added with the other short DOI, and then one with `10.1000/new`
- **THEN** the first exists already, the second is created with the details from the registry, and the third exists already

##### Example: text that is not a DOI

- **GIVEN** an item on the server and one in the local database whose fields `DOI` hold `n/a`
- **WHEN** an item is to be created with the DOI `n/a`, and a list with `n/a` is tried with `dry_run`
- **THEN** the item is created without a request for the items of the library, and the list has nothing that is already in Zotero

##### Example: two checks at the same time

- **GIVEN** two checks that read the changes of the library, of which the one that read an older state ends last
- **WHEN** the next check uses what they found
- **THEN** it uses the newer state

##### Example: one DOI twice in a list

- **GIVEN** a list with `10.1000/new`, `https://doi.org/10.1000/NEW` and `http://dx.doi.org/10.1000/new`, and a library without this DOI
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

---
### Requirement: A merge makes nothing public without a question

What is in My Publications is public. The merge SHALL NOT decide whether something would become public. It SHALL stop before its first write when one of these is in My Publications, or when the server gives no clear answer about that:

- the kept item or a duplicate,
- an attachment or a note below one of them,
- what is below such an attachment or note: an image in a note, or an annotation in a file.

The trash SHALL make no difference, because an item in the trash keeps its place in My Publications. The server names `inPublications` only for an item that is there, so an answer without the name, or with false, means that the item is not there. Any other answer than true or false is not clear. When the server does not give a complete list of what is below an item, an attachment or a note, the merge SHALL stop before its first write too. The server refuses this list with status 400 for an attachment that can have no annotations: a link to a web address, or a file whose `contentType` is not `application/pdf`, `application/epub+zip` or `text/html`. Such an attachment has nothing below it. For a note or any other attachment, status 400 is a missing list.

The error SHALL list the key and the type of everything that is in My Publications or without a clear answer. It SHALL list each value that the merge would write to the kept item whole, with its field and the key of the duplicate; of `extra`, the relations, the tags and the collections, the part that the kept item does not have. It SHALL list each attachment and note that the merge would move. It SHALL say that others may be able to see everything that the kept item has after the merge, what it had before included, and everything that is moved to it; when it lists collections or relations, it SHALL say that Zotero does not show these to others. It SHALL name the duplicates of the list, because the merge deletes them and they are not in My Publications any more afterwards, and SHALL say that the kept item does not take their place there, unless it is there already. It SHALL name the ways to go on: to take what is listed out of My Publications and run the same merge again, or, after the user agreed, to set the optional parameter `allow_my_publications` to true, with the fields that the user does not want there in `drop_fields`. When a duplicate also has a value that the kept item cannot have, one error SHALL ask both questions, and each one needs its own answer.

With `allow_my_publications` the merge SHALL NOT look for My Publications and SHALL NOT stop because of it. When the parameter is neither true nor false, the merge SHALL return an error and SHALL NOT write anything. Without anything in My Publications, the merge SHALL NOT ask, whatever the parameter is.

The merge SHALL NOT put anything into My Publications. A duplicate leaves it only because the merge deletes the duplicate. The kept item, and everything below the items, SHALL stay in My Publications or out of it as they were. Of an attachment or a note that it moves, the merge SHALL change nothing but the parent. While something is in My Publications, or with `allow_my_publications`, an error SHALL NOT propose to write a value into the kept item.

Two things are not seen. Something can be put into My Publications by another client after the merge has read it and before the merge ends. And something can be put there in the Zotero app and not be synced yet. The README SHALL say so.

#### Scenario: Something is in My Publications

- **WHEN** an item of a merge, or something below one, is in My Publications
- **THEN** nothing is written until the user has agreed or it has been taken out

##### Example: every place

- **GIVEN** a kept item with a note, an image in that note and a file, a duplicate with a language, a note and an image in that note, and a duplicate with a tag, a file, an annotation in that file and a file that can have no annotations
- **WHEN** one of these eleven has `inPublications` true, `"yes"`, `null`, `0`, `1` or a list, in the trash or not, and they are merged
- **THEN** the tool returns an error that lists this one and no other one as in My Publications, the language, the tag and what would be moved, and no write request is sent; only when this one is a duplicate, the error says that it is not in My Publications any more afterwards and that the kept item does not take its place; with `allow_my_publications` the merge is done

##### Example: nothing is there

- **GIVEN** the same items, all without `inPublications` or all with false
- **WHEN** they are merged, with `allow_my_publications` true, false, `null` or not given
- **THEN** the merge is done, and the result does not name My Publications

##### Example: nothing to write

- **GIVEN** a kept item in My Publications, and a duplicate that has nothing which the kept item lacks and nothing below it
- **WHEN** they are merged
- **THEN** the tool returns an error that lists the kept item, and no write request is sent

##### Example: every field

- **GIVEN** a kept item in My Publications without any content, and a duplicate of the same type that has a value in every field of the type, in a field that this version does not know, a contributor, a related item, two tags and a collection, for a journal article, a conference paper and a presentation
- **WHEN** they are merged
- **THEN** the tool returns an error that lists each field with its value and says that Zotero does not show others the collections and the related items, and no write request is sent; with `allow_my_publications` and `drop_fields` for all of them the merge is done, the kept item is as it was, and the result lists the values

##### Example: taken out of My Publications

- **GIVEN** a kept item, a file below it and a note below a duplicate, all three in My Publications
- **WHEN** they are taken out one after the other with `zotero_set_in_my_publications`, and the same merge is run before each of these steps and after the last one
- **THEN** only the last merge is done

##### Example: what the merge changes

- **GIVEN** a duplicate and a note below it in My Publications, and a kept item that is not there
- **WHEN** they are merged with `allow_my_publications`
- **THEN** the kept item is still not there, everything that was moved is as it was except for its parent, and the result lists `inPublications` of the duplicate; when both items are there, the error of the merge without the parameter does not say that the kept item does not take the place, and after the merge the kept item is still there

##### Example: a value without a place

- **GIVEN** a journal article in My Publications to keep, and a conference paper with an ISBN and a short title
- **WHEN** they are merged without a parameter, with `drop_fields` `ISBN` only, with `allow_my_publications` only, and with both
- **THEN** the first error asks both questions, the second one only about My Publications, the third one only about the ISBN, and the last merge is done; no error proposes to write the ISBN into another field

##### Example: refused write to a public item

- **GIVEN** a server that refuses the write to the kept item with status 400
- **WHEN** a duplicate with a language is merged with `allow_my_publications` into an item in My Publications, and without it into one that is not there
- **THEN** both errors name `drop_fields`, and only the second one proposes to write a value into the kept item

##### Example: answer that is missing

- **GIVEN** a server that does not give a complete list of what is below the kept item, or below a note or a PDF file of one of the items, or that answers with status 400 for a note or a PDF file
- **WHEN** they are merged
- **THEN** the tool returns an error, which names that item when the server answered, and no write request is sent; when the server answers with status 400 for a link to a web page and for a ZIP file, the merge is done

##### Example: parameter that is not true or false

- **GIVEN** a kept item in My Publications
- **WHEN** a duplicate is merged with `allow_my_publications` `"true"`, `1` or a list
- **THEN** the tool returns an error, and no write request is sent
