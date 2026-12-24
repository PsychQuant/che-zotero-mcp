## MODIFIED Requirements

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
