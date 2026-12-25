## MODIFIED Requirements

### Requirement: A merge makes nothing public without a question

An item in My Publications is public, except when it is in the trash: the server shows nothing that is in the trash on the public pages, and it keeps the mark of My Publications there. The server names `inPublications` and `deleted` only for an item that is there, so an item without the name is not there. An answer about My Publications that is there but is neither true nor false is not clear, and neither is an answer about the trash that is not true, false or a number.

The state of the two items SHALL decide in this way what the merge does with a value that a duplicate would give the kept item:

| Kept item: trash | Kept item: My Publications | Duplicate: My Publications | Duplicate: trash | The merge |
| --- | --- | --- | --- | --- |
| in it, or not clear | any | any | any | stops, because the kept item is in the trash |
| not in it | not there | any | any | writes the value; nothing becomes public |
| not in it | there, or not clear | there | not in it | writes the value; it is public already |
| not in it | there, or not clear | there | in it, or not clear | stops and lists the value |
| not in it | there, or not clear | not there, or not clear | any | stops and lists the value |

In the second row, the mark of My Publications of a duplicate stops the merge as a value that the kept item does not get, as the requirement "A merge loses no content without a word" says.

When the merge stops because of the last two rows, it SHALL do so before its first write. This applies to every field that the merge writes to the kept item, whatever its name is: the creators, the relations, the lines of `extra`, the tags, the collections, and a field that Zotero adds later. The public pages do not list the tags, but the public search finds an item by its tag. They show neither the collections nor the related items; the merge asks about these too, because it does not change a public item without a question, and the error SHALL say that others cannot see them. When a listed duplicate is in My Publications and in the trash, the error SHALL say that an item in the trash is not public. The error SHALL list each of these values whole, with its field and the key of the duplicate; of `extra`, the relations, the tags and the collections, the part that the kept item does not have. It SHALL name the two ways to go on: to take the kept item out of My Publications and run the same merge again, or to name the fields in `drop_fields`. It SHALL list with them what else the merge with these names loses, as the requirement "A merge loses no content without a word" says. It SHALL NOT propose to write the values into another field of the kept item. The merge SHALL NOT take an item out of My Publications by itself. When the server refuses the write to a public kept item, the error SHALL NOT propose to write a value into the kept item.

An attachment or a note is public only when the server says so of itself, not because its parent is. The merge SHALL change nothing but the parent of an attachment or a note that it moves, so that a private one stays private.

#### Scenario: The kept item is public

- **WHEN** a merge would write a value of a duplicate to a kept item in My Publications
- **THEN** it does so only when that duplicate is in My Publications too, and not in the trash

##### Example: every field

- **GIVEN** a kept item in My Publications without any content, and a duplicate of the same type that is not there and has a value in every field of the type, in a field that this version does not know, a contributor, a related item, two tags and a collection, for a journal article, a conference paper and a presentation
- **WHEN** they are merged, and when a duplicate has only one of these fields
- **THEN** the tool returns an error that lists each field with its value, and no write request is sent; with `drop_fields` for all of them the merge is done, the kept item is as it was, and the result lists the values

##### Example: taken out of My Publications

- **GIVEN** a kept item in My Publications with the line `Known` in `extra`, and a duplicate that is not there with the lines `PMID: 1` and `Known`
- **WHEN** they are merged, then the kept item is taken out of My Publications with `zotero_set_in_my_publications`, and they are merged again
- **THEN** the first merge returns an error that lists `PMID: 1`, and after the second one the kept item has both lines

##### Example: every state of both items

- **GIVEN** a kept item and a duplicate with a language, each one with no `inPublications`, false, true or `"yes"`, and with no `deleted`, `0`, `1` or `"yes"`
- **WHEN** they are merged in each of the 256 combinations
- **THEN** each merge does what the table says, and one that stops has sent no write request

##### Example: duplicate in the trash

- **GIVEN** a kept item in My Publications, a duplicate that is there and in the trash with an abstract, and a duplicate that is there and not in the trash with a language
- **WHEN** they are merged
- **THEN** the tool returns an error that lists the abstract, says that an item in the trash is not public, and does not list the language; with `drop_fields` `abstractNote` the merge is done, and the kept item gets the language and not the abstract

##### Example: answer that is not clear

- **GIVEN** an item for which the server gives `inPublications` as `"yes"`, as `null`, as `0`, `1` or `7`, or as a list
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
