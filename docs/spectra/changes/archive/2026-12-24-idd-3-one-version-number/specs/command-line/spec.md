## ADDED Requirements

### Requirement: The program states one version number

The number that `--version` prints, the number in the MCP server information and the number in the `User-Agent` of outgoing requests SHALL be the same. The source SHALL contain it in one place.

#### Scenario: A release changes the number

- **WHEN** the number in `Version.swift` is changed
- **THEN** the program states the new number everywhere

##### Example: no second number in the source

- **GIVEN** the Swift files below `Sources`
- **WHEN** they are searched for text in quotation marks that contains a number of the form `x.y.z`
- **THEN** the only one is in `Version.swift`
