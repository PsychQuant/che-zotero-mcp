## MODIFIED Requirements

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
