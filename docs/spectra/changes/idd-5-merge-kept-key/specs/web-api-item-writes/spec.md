## ADDED Requirements

### Requirement: A merge never deletes the item that it keeps

When `keep_key` is also one of `delete_keys`, the merge action of `zotero_find_duplicates` SHALL return an error and SHALL NOT write anything.

#### Scenario: The kept item is listed for deletion

- **WHEN** `delete_keys` contains `keep_key`
- **THEN** the tool returns an error and every item still exists

##### Example: kept key among the keys to delete

- **GIVEN** the items `KEEP0001` and `DUPL0001`
- **WHEN** they are merged with `keep_key` `KEEP0001` and `delete_keys` `DUPL0001` and `KEEP0001`
- **THEN** the tool returns an error and no write request is sent
