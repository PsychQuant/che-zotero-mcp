## MODIFIED Requirements

### Requirement: Merging duplicates uses the server's content

The merge action of `zotero_find_duplicates` SHALL read the kept item and every duplicate from the Web API before it writes. It SHALL send everything that it changes on the kept item, such as tags, collections and filled fields, in one write. A field, the creators included, is filled only when it is empty on the server. Tags SHALL keep their `type`; a tag that several of the items have SHALL stay as the kept item has it or, when the kept item does not have it, as the first duplicate has it. The duplicates SHALL be deleted only after that write, and only when their content is still what the merge read.

#### Scenario: The local database is behind

- **WHEN** the kept item or a duplicate has tags, collections or a value of a field on the server that the local database does not have
- **THEN** the kept item has all these tags and collections afterwards, and each field that its item type has holds the kept item's value or, when that was empty, the value of the first duplicate that has one; `extra`, the relations and `inPublications` follow the requirement "A merge loses no content without a word"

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

### Requirement: A merge refuses items that it cannot carry over

The merge action of `zotero_find_duplicates` SHALL return an error, and SHALL NOT write anything, when the kept item or a duplicate cannot be read from the Web API, is an attachment, a note or an annotation, comes without a list of tags or a list of collections, or has relations that the merge has to compare and cannot read. It SHALL do the same when the kept item is in the trash, when the server does not give a complete list of the child items of a duplicate, when `delete_keys` has more than 50 different keys, and, in the personal library, when the server does not say that the API key has access to notes.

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

##### Example: incomplete list of child items

- **GIVEN** the server says that a duplicate has three child items and lists two, or does not give the list
- **WHEN** the duplicate is merged
- **THEN** the tool returns an error and no write request is sent

##### Example: more than 50 duplicates

- **GIVEN** 51 duplicates
- **WHEN** they are merged in one call
- **THEN** the tool returns an error that names the limit and no write request is sent

##### Example: unreadable relations

- **GIVEN** a duplicate or a kept item whose `relations` are a text, or name an address that is not a text, and another item of the merge without them or with other ones
- **WHEN** they are merged
- **THEN** the tool returns an error that names the item and no write request is sent

### Requirement: A change during a merge stops the deletion

After the last move and before the deletion, the merge SHALL read the child items of every duplicate, every duplicate and the kept item again. It SHALL delete only when no duplicate has a child item, every duplicate has the content that the merge read first, and the kept item is not in the trash and has everything that the merge carries over. Having it means that, compared with the kept item as it is then, no duplicate has a value that the merge would still add or that has no place, nor another value that the merge did not find at its first read; a value that another client replaced is lost in the same way as one that it removed. Spaces around a text are not a difference, because the server does not store them. The deletion SHALL carry the version number that the library had at the first of these reads, so that the server refuses it when anything in the library changed since then.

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

### Requirement: A merge loses no content without a word

The merge action of `zotero_find_duplicates` SHALL look at everything that the server gives for a duplicate, except what identifies the item and where it is: its key, version, item type, dates of adding and changing, whether it is in the trash, and its parent. Each value SHALL end in one of these ways:

- The kept item gets it when the kept item has nothing there: every field, the creators and the relations. Of several duplicates, the first one that has a value gives it.
- The kept item has the same value already.
- The kept item has another value. That one stays, and the result SHALL list the whole value of the duplicate with its key. Lines of a value after the first SHALL be indented, so that the content of an item does not look like a line of the report.
- The kept item cannot have the field, because the server does not give this field for its item type. The merge SHALL then stop before its first write, with an error that lists each such value and names the parameter `drop_fields`. It SHALL treat `inPublications` in the same way, because My Publications is public and the merge does not publish an item.

Two fields hold several values. A line of `extra` that the kept item does not have SHALL be added below its own lines, except when it is of the form `Label: value` and the kept item has that label with another value: that line is listed as another value. A related item that the kept item does not have SHALL be added to its relations, except the items of the merge itself.

The optional parameter `drop_fields` names fields whose values are not taken over. The merge SHALL leave them out and list their values in the result. When `drop_fields` is not a list of names, or a name is not a field of a duplicate, the merge SHALL return an error and SHALL NOT write anything. Tags and collections cannot be named.

When the server refuses the write to the kept item because a field or a creator type is not valid (status 400), the error SHALL list the values of the duplicates that the write put into empty fields, and SHALL say that `drop_fields` leaves the field of every duplicate out.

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

##### Example: unclear deletion after a copy

- **GIVEN** a duplicate with another date, and a deletion that gets no answer
- **WHEN** it is merged
- **THEN** the error lists that date

##### Example: kept item gets another value during the merge

- **GIVEN** a value that the merge wrote to the kept item (a language, the creators, a line of `extra`) or that both items had from the start (a date), and another client that replaces it on the kept item during the merge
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

- **GIVEN** a journal article without creators to keep, and a conference paper with a series editor, which the server does not accept for a journal article
- **WHEN** it is merged
- **THEN** the tool returns an error with the reason of the server, the name of the series editor and the name `drop_fields`, nothing is deleted, and with `drop_fields` `creators` the merge is done and the result lists the series editor

##### Example: name that no duplicate has

- **GIVEN** two journal articles
- **WHEN** they are merged with `drop_fields` `isbn`, `tags`, `collections` or `key`, or with a number in the list
- **THEN** the tool returns an error, and no write request is sent
