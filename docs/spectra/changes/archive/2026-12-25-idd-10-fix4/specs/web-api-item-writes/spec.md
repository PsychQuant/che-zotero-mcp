## ADDED Requirements

### Requirement: A merge makes nothing public without a question

An item in My Publications is public. The server names `inPublications` only for an item that is there, so an item without that name is not there. An answer that is there but is neither true nor false is not clear: a kept item with such an answer SHALL count as public, and a duplicate with such an answer SHALL count as not public.

When the kept item is public, and a duplicate that is not would give it the value of any field, the merge SHALL stop before its first write. This applies to every field that the merge writes to the kept item, whatever its name is: the creators, the relations, the lines of `extra`, the tags, the collections, and a field that Zotero adds later. The public pages do not list the tags, but the public search finds an item by its tag. The error SHALL list each of these values whole, with its field and the key of the duplicate; of `extra`, the relations, the tags and the collections, the part that the kept item does not have. It SHALL name the two ways to go on: to take the kept item out of My Publications and run the same merge again, or to name the fields in `drop_fields`. It SHALL list with them what else the merge with these names loses, as the requirement "A merge loses no content without a word" says. It SHALL NOT propose to write the values into another field of the kept item. The merge SHALL NOT take an item out of My Publications by itself. When the server refuses the write to a public kept item, the error SHALL NOT propose to write a value into the kept item.

An attachment or a note is public only when the server says so of itself, not because its parent is. The merge SHALL change nothing but the parent of an attachment or a note that it moves, so that a private one stays private.

#### Scenario: The kept item is public

- **WHEN** a merge would write a value of a duplicate to a kept item in My Publications
- **THEN** it does so only when that duplicate is in My Publications too

##### Example: every field

- **GIVEN** a kept item in My Publications without any content, and a duplicate of the same type that is not there and has a value in every field of the type, in a field that this version does not know, a contributor, a related item, two tags and a collection, for a journal article, a conference paper and a presentation
- **WHEN** they are merged, and when a duplicate has only one of these fields
- **THEN** the tool returns an error that lists each field with its value, and no write request is sent; with `drop_fields` for all of them the merge is done, the kept item is as it was, and the result lists the values

##### Example: taken out of My Publications

- **GIVEN** a kept item in My Publications with the line `Known` in `extra`, and a duplicate that is not there with the lines `PMID: 1` and `Known`
- **WHEN** they are merged, then the kept item is taken out of My Publications with `zotero_set_in_my_publications`, and they are merged again
- **THEN** the first merge returns an error that lists `PMID: 1`, and after the second one the kept item has both lines

##### Example: answer that is not clear

- **GIVEN** an item for which the server gives `inPublications` as `"yes"`, as `null`, as `7` or as a list
- **WHEN** it is the kept item and a duplicate has a language, or it is the duplicate with a language and the kept item is in My Publications
- **THEN** the tool returns an error that lists the language, and no write request is sent; when the server gives no `inPublications`, or gives false, for the kept item, the merge is done

##### Example: nothing becomes public

- **GIVEN** a kept item in My Publications with a date
- **WHEN** a duplicate that is there too and has a language is merged into it, and when one that is not there and has another date, a tag that the kept item has, and a note is
- **THEN** both merges are done, the kept item keeps its date, and the note is not in My Publications

##### Example: several duplicates

- **GIVEN** a journal article in My Publications to keep, a duplicate that is there too with the language `en`, and a conference paper that is not there with an ISBN, a short title and the language `de`
- **WHEN** they are merged
- **THEN** the tool returns an error that lists the ISBN as a value that the kept item cannot have and the short title as one that would be public, and not the language `en`; with `drop_fields` for these two the kept item gets the language `en`; when the server refuses the write of the language to a public kept item, the error names `drop_fields` and does not propose to write a value into the kept item

## MODIFIED Requirements

### Requirement: A merge loses no content without a word

The merge action of `zotero_find_duplicates` SHALL look at everything that the server gives for a duplicate, except what identifies the item and where it is: its key, version, item type, dates of adding and changing, whether it is in the trash, and its parent. Each value SHALL end in one of these ways:

- The kept item gets it when the kept item has nothing there: every field, the creators and the relations. Of several duplicates, the first one that has a value gives it. When that would make the value public, the requirement "A merge makes nothing public without a question" applies first.
- The kept item has the same value already.
- The kept item has another value. That one stays, and the result SHALL list the whole value of the duplicate with its key. Lines of a value, of the title and of a tag after the first SHALL be indented, so that the content of an item does not look like a line of the report.
- The caller names the field in the parameter `drop_fields`. The kept item does not get it, and the result SHALL list the value.
- The kept item cannot have the field, because the server does not give this field for its item type, or cannot have the creators, because one of them has a creator type that the server does not name for its item type. The merge SHALL then stop before its first write, with an error that lists each such value and the names that `drop_fields` needs. It SHALL also list every other value of the duplicates that the merge with these names loses: `drop_fields` leaves a field out for every duplicate, so this includes a value that the kept item could have had. It SHALL treat `inPublications` in the same way, because My Publications is public and the merge does not publish an item. When the item types differ, the merge SHALL ask the server which creator types the kept item can have, and SHALL stop before its first write when it gets no answer: the server stores an `author` as another creator type where there are no authors.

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

##### Example: tags and collections that are left out

- **GIVEN** two duplicates with tags that the kept item does not have, the first one also with a tag and a collection that it has, another collection and a language
- **WHEN** they are merged with `drop_fields` `tags` and `collections`
- **THEN** the kept item has its own tags and collections and the language, and the result lists the tags and the collection that it did not get with the keys of the duplicates

##### Example: name that no duplicate has

- **GIVEN** two journal articles
- **WHEN** they are merged with `drop_fields` `isbn`, `key`, `version` or `itemType`, or with a number in the list
- **THEN** the tool returns an error, and no write request is sent
