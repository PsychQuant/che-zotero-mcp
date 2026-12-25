## MODIFIED Requirements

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
### Requirement: A merge makes nothing public without a question

What is in My Publications is public. The merge SHALL NOT decide whether what it writes or moves would become public. It SHALL stop before its first write when one of these is in My Publications, or when the server gives no clear answer about that:

- the kept item or a duplicate,
- an attachment or a note below one of them,
- what is below such an attachment or note: an image in a note, or an annotation in a file.

The trash SHALL make no difference, because an item in the trash keeps its place in My Publications. The server names `inPublications` only for an item that is there, so an answer without the name, or with false, means that the item is not there. Any other answer than true or false is not clear. When the server does not give a complete list of what is below an item, an attachment or a note, the merge SHALL stop before its first write too. The server refuses this list with status 400 for a file of a kind that can have no annotations; such a file has nothing below it.

The error SHALL list the key and the type of everything that is in My Publications or without a clear answer. It SHALL list each value that the merge would write to the kept item whole, with its field and the key of the duplicate; of `extra`, the relations, the tags and the collections, the part that the kept item does not have. It SHALL list each attachment and note that the merge would move. It SHALL name the ways to go on: to take what is listed out of My Publications and run the same merge again, or, after the user agreed, to set the optional parameter `allow_my_publications` to true, with the fields that the user does not want there in `drop_fields`. When a duplicate also has a value that the kept item cannot have, one error SHALL ask both questions, and each one needs its own answer.

With `allow_my_publications` the merge SHALL NOT look for My Publications and SHALL NOT stop because of it. When the parameter is neither true nor false, the merge SHALL return an error and SHALL NOT write anything. Without anything in My Publications, the merge SHALL NOT ask, whatever the parameter is.

The merge SHALL NOT put anything into My Publications or take anything out, and SHALL change nothing but the parent of an attachment or a note that it moves. While something is in My Publications, or with `allow_my_publications`, an error SHALL NOT propose to write a value into the kept item.

Two things are not seen. Something can be put into My Publications by another client after the merge has read it and before the merge ends. And something can be put there in the Zotero app and not be synced yet. The README SHALL say so.

#### Scenario: Something is in My Publications

- **WHEN** an item of a merge, or something below one, is in My Publications
- **THEN** nothing is written until the user has agreed or it has been taken out

##### Example: every place

- **GIVEN** a kept item with a note, an image in that note and a file, a duplicate with a language, a note and an image in that note, and a duplicate with a tag, a file, an annotation in that file and a file that can have no annotations
- **WHEN** one of these eleven has `inPublications` true, `"yes"`, `null`, `0`, `1` or a list, in the trash or not, and they are merged
- **THEN** the tool returns an error that lists this one and no other one as in My Publications, the language, the tag and what would be moved, and no write request is sent; with `allow_my_publications` the merge is done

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
- **THEN** the tool returns an error that lists each field with its value, and no write request is sent; with `allow_my_publications` and `drop_fields` for all of them the merge is done, the kept item is as it was, and the result lists the values

##### Example: taken out of My Publications

- **GIVEN** a kept item, a file below it and a note below a duplicate, all three in My Publications
- **WHEN** they are taken out one after the other with `zotero_set_in_my_publications`, and the same merge is run before each of these steps and after the last one
- **THEN** only the last merge is done

##### Example: what the merge changes

- **GIVEN** a duplicate and a note below it in My Publications, and a kept item that is not there
- **WHEN** they are merged with `allow_my_publications`
- **THEN** the kept item is still not there, everything that was moved is as it was except for its parent, and the result lists `inPublications` of the duplicate; when both items are there, the kept item still is

##### Example: a value without a place

- **GIVEN** a journal article in My Publications to keep, and a conference paper with an ISBN and a short title
- **WHEN** they are merged without a parameter, with `drop_fields` `ISBN` only, with `allow_my_publications` only, and with both
- **THEN** the first error asks both questions, the second one only about My Publications, the third one only about the ISBN, and the last merge is done; no error proposes to write the ISBN into another field

##### Example: refused write to a public item

- **GIVEN** a server that refuses the write to the kept item with status 400
- **WHEN** a duplicate with a language is merged with `allow_my_publications` into an item in My Publications, and without it into one that is not there
- **THEN** both errors name `drop_fields`, and only the second one proposes to write a value into the kept item

##### Example: answer that is missing

- **GIVEN** a server that does not give a complete list of what is below the kept item, or below a note or a PDF file of one of the items
- **WHEN** they are merged
- **THEN** the tool returns an error, which names that item when the server answered, and no write request is sent

##### Example: parameter that is not true or false

- **GIVEN** a kept item in My Publications
- **WHEN** a duplicate is merged with `allow_my_publications` `"true"`, `1` or a list
- **THEN** the tool returns an error, and no write request is sent
