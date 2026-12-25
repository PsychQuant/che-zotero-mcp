## MODIFIED Requirements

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

- **GIVEN** a duplicate whose `relations` are a text, or name an address that is not a text; or a kept item with such relations, and a duplicate with other ones
- **WHEN** they are merged
- **THEN** the tool returns an error that names the item and no write request is sent; a duplicate without relations is merged into such a kept item, whose relations stay as they are

### Requirement: A merge loses no content without a word

The merge action of `zotero_find_duplicates` SHALL look at everything that the server gives for a duplicate, except what identifies the item and where it is: its key, version, item type, dates of adding and changing, whether it is in the trash, and its parent. Each value SHALL end in one of these ways:

- The kept item gets it when the kept item has nothing there: every field, the creators and the relations. Of several duplicates, the first one that has a value gives it.
- The kept item has the same value already.
- The kept item has another value. That one stays, and the result SHALL list the whole value of the duplicate with its key. Lines of a value, of the title and of a tag after the first SHALL be indented, so that the content of an item does not look like a line of the report.
- The kept item cannot have the field, because the server does not give this field for its item type, or cannot have the creators, because one of them has a creator type that the server does not name for its item type. The merge SHALL then stop before its first write, with an error that lists each such value and names the parameter `drop_fields`. It SHALL treat `inPublications` in the same way, because My Publications is public and the merge does not publish an item. When the item types differ, the merge SHALL ask the server which creator types the kept item can have, and SHALL stop before its first write when it gets no answer: the server stores an `author` as another creator type where there are no authors.

Two fields hold several values. A line of `extra` that the kept item does not have SHALL be added below its own lines, except when it is of the form `Label: value` and the kept item has that label with another value: that line is listed as another value. A related item that the kept item does not have SHALL be added to its relations, except the items of the merge itself.

The optional parameter `drop_fields` names fields whose values are not taken over. The merge SHALL leave them out and list their values in the result. When `drop_fields` is not a list of names, or a name is not a field of a duplicate, the merge SHALL return an error and SHALL NOT write anything. Tags and collections cannot be named.

When the server refuses the write to the kept item as not valid (status 400), the error SHALL list the values of the duplicates that the write put into empty fields and those that the kept item does not get, and SHALL say that `drop_fields` leaves the field of every duplicate out.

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

##### Example: creators that it can have

- **GIVEN** a presentation without creators to keep, and a journal article with a contributor
- **WHEN** it is merged
- **THEN** the kept item has the contributor; when the server does not answer which creator types a presentation can have, the tool returns an error and no write request is sent

##### Example: refused write

- **GIVEN** two duplicates with the languages `en` and `de`, and a server that refuses the write to the kept item with status 400
- **WHEN** they are merged
- **THEN** the error lists both languages with the keys of the duplicates and names `drop_fields`, and nothing is deleted

##### Example: name that no duplicate has

- **GIVEN** two journal articles
- **WHEN** they are merged with `drop_fields` `isbn`, `tags`, `collections` or `key`, or with a number in the list
- **THEN** the tool returns an error, and no write request is sent
