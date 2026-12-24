## MODIFIED Requirements

### Requirement: A merge that cannot finish deletes nothing

The merge SHALL write in this order: the kept item, each child item, the deletion of all duplicates in one request. When a step fails, or the server gives no answer, the merge SHALL stop and SHALL NOT start another write. It SHALL return an error that names the step and the cause, what was written to the kept item, the child items that were moved and those that are not confirmed as moved. The error SHALL say that nothing was deleted, except when the deletion itself got no clear answer: then it SHALL say that it is not known whether the duplicates were deleted. A clear answer is a refusal with a status from 400 to 499. The error SHALL say that the same merge can be run again when the cause is gone or, after a deletion without a clear answer, that the merge is complete when the duplicates are gone and has to be run again when they are still there. A merge that stops before it sent any write SHALL return an error that says that nothing was changed.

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

### Requirement: A read never takes an answer from a cache

Every read that `ZoteroWebAPI` makes with the API key of the server SHALL ask the server and SHALL NOT accept an answer from a local cache, because a write or a deletion is based on what a read says.

#### Scenario: A read before a write

- **WHEN** a tool reads from the Web API
- **THEN** the request does not allow an answer from a cache

##### Example: seven tools that write

- **GIVEN** an item and a collection
- **WHEN** `zotero_add_to_collection`, `zotero_set_in_my_publications`, `zotero_delete_item`, `zotero_delete_collection`, `zotero_create_collection`, `zotero_normalize_titles` or the merge action of `zotero_find_duplicates` reads before it writes
- **THEN** none of its reads accepts an answer from a cache

## ADDED Requirements

### Requirement: A merge waits for changes that Zotero has not synced

The merge SHALL look in the local Zotero database, in the library of the merge, for attachments and notes directly below each duplicate that have changes which Zotero has not sent to the server yet. It SHALL look before the first write and again right before the deletion. When there is such an item, or the database cannot be read, the merge SHALL stop with an error that names the items or the reason, and SHALL NOT delete anything. A child item that is synced SHALL NOT stop the merge, wherever the local database has it.

#### Scenario: The Zotero app has child items that the server does not know

- **WHEN** Zotero has not synced an attachment or a note below a duplicate
- **THEN** the duplicate still exists, so that the next sync does not delete that child item

##### Example: new note that is not synced yet

- **GIVEN** the note `LOCAL001` below the duplicate is only in the local database
- **WHEN** the duplicate is merged
- **THEN** the tool returns an error that names `LOCAL001` and asks to sync Zotero first, and no write request is sent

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
