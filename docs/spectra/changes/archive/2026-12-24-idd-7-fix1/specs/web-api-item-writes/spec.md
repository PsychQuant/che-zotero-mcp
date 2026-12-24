## MODIFIED Requirements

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

### Requirement: A merge that cannot finish deletes nothing

The merge SHALL write in this order: the kept item, each child item, the deletion of all duplicates in one request. When a step fails, or the server gives no answer, the merge SHALL stop and SHALL NOT start another write. It SHALL return an error that names the step and the cause, what was written to the kept item, the child items that were moved and those that are not confirmed as moved. The error SHALL say that nothing was deleted, except when the deletion itself got no clear answer: then it SHALL say that it is not known whether the duplicates were deleted. A clear answer is a refusal with a status from 400 to 499. The error SHALL say that the same merge can be run again when the cause is gone or, after a deletion without a clear answer, that the merge is complete when the duplicates are gone. A merge that stops before its first write SHALL return an error that says that nothing was changed.

#### Scenario: A step of a merge fails

- **WHEN** a request of a merge fails or gets no answer
- **THEN** the merge stops there, and every item that existed before still exists unless the request that got no clear answer was the deletion

##### Example: read before the first write

- **GIVEN** the server answers the read of the kept item, of a duplicate, of its child items or of the permissions of the API key with 500, or the connection ends without an answer
- **WHEN** a duplicate is merged
- **THEN** the tool returns an error with the words "Nothing was changed", and no write request is sent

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
- **THEN** the tool returns an error that says that it is not known whether the server deleted the duplicates and does not say that the same merge can be run again, and all child items are below the kept item

##### Example: deletion that the server refuses

- **GIVEN** all child items were moved
- **WHEN** the server answers the deletion with 403
- **THEN** the tool returns an error with `403` that says that nothing was deleted, and all items exist

### Requirement: A change during a merge stops the deletion

After the last move and before the deletion, the merge SHALL read the child items of every duplicate, every duplicate and the kept item again. It SHALL delete only when no duplicate has a child item, every duplicate has the content that the merge read first, and the kept item is not in the trash and has everything that the merge carries over. The deletion SHALL carry the version number that the library had at the first of these reads, so that the server refuses it when anything in the library changed since then.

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

## ADDED Requirements

### Requirement: A read never takes an answer from a cache

Every read that `ZoteroWebAPI` makes with the API key of the server SHALL ask the server and SHALL NOT accept an answer from a local cache, because a write or a deletion is based on what a read says.

#### Scenario: A read before a write

- **WHEN** a tool reads from the Web API
- **THEN** the request does not allow an answer from a cache

##### Example: every tool that writes

- **GIVEN** an item and a collection
- **WHEN** `zotero_add_to_collection`, `zotero_set_in_my_publications`, `zotero_delete_item`, `zotero_delete_collection`, `zotero_create_collection`, `zotero_normalize_titles` or the merge action of `zotero_find_duplicates` reads before it writes
- **THEN** none of its reads accepts an answer from a cache
