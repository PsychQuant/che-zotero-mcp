## MODIFIED Requirements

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
### Requirement: A merge loses no content without a word

The merge action of `zotero_find_duplicates` SHALL look at everything that the server gives for a duplicate, except what identifies the item and where it is: its key, version, item type, dates of adding and changing, whether it is in the trash, and its parent. Each value SHALL end in one of these ways:

- The kept item gets it when the kept item has nothing there: every field, the creators and the relations. Of several duplicates, the first one that has a value gives it.
- The kept item has the same value already.
- The kept item has another value. That one stays, and the result SHALL list the whole value of the duplicate with its key. Lines of a value, of the title and of a tag after the first SHALL be indented, so that the content of an item does not look like a line of the report.
- The caller names the field in the parameter `drop_fields`. The kept item does not get it, and the result SHALL list the value.
- The kept item cannot have the field, because the server does not give this field for its item type, or cannot have the creators, because one of them has a creator type that the server does not name for its item type. The merge SHALL then stop before its first write, with an error that lists each such value and the names that `drop_fields` needs. It SHALL also list every other value of the duplicates that the merge with these names loses: `drop_fields` leaves a field out for every duplicate, so this includes a value that the kept item could have had. It SHALL treat `inPublications` in the same way, because My Publications is public and the merge does not publish an item. When the item types differ, the merge SHALL ask the server which creator types the kept item can have, and SHALL stop before its first write when it gets no answer: the server stores an `author` as another creator type where there are no authors.

Two fields hold several values. A line of `extra` that the kept item does not have SHALL be added below its own lines, except when it is of the form `Label: value` and the kept item has that label with another value: that line is listed as another value. A related item that the kept item does not have SHALL be added to its relations, except the items of the merge itself.

The optional parameter `drop_fields` names fields whose values are not taken over. The merge SHALL leave them out and list their values in the result. When `drop_fields` is not a list of names, or a name is not a field of a duplicate, the merge SHALL return an error and SHALL NOT write anything. Tags and collections cannot be named.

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

##### Example: My Publications

- **GIVEN** a duplicate in My Publications, and a kept item that is not
- **WHEN** it is merged
- **THEN** the tool returns an error that says so; with `drop_fields` `inPublications` the merge is done, and the kept item is still not in My Publications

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

##### Example: name that no duplicate has

- **GIVEN** two journal articles
- **WHEN** they are merged with `drop_fields` `isbn`, `tags`, `collections` or `key`, or with a number in the list
- **THEN** the tool returns an error, and no write request is sent
