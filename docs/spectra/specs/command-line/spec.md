# command-line Specification

## Purpose

What the `CheZoteroMCP` program does with its command-line arguments, apart from running as an MCP server.

## Requirements

### Requirement: The program prints its version

With the argument `--version`, the program SHALL print its version number in the form `x.y.z`, alone on one line of standard output, and end with status 0. It SHALL NOT start the server, open a database or read standard input. The version number in the MCP server information SHALL come from the same constant.

#### Scenario: Version asked by a hook

- **WHEN** the program is started with `--version`
- **THEN** it prints the version and ends

##### Example: standard input stays open

- **GIVEN** a home folder without a Zotero database, and a standard input that stays open
- **WHEN** the program is started with `--version`
- **THEN** it ends with status 0, standard output is the version number and a line break, and standard error is empty

---
### Requirement: The program states one version number

The number that `--version` prints, the number in the MCP server information and the number in the `User-Agent` of outgoing requests SHALL be the same. The source SHALL contain it in one place.

#### Scenario: A release changes the number

- **WHEN** the number in `Version.swift` is changed
- **THEN** the program states the new number everywhere

##### Example: no second number in the source

- **GIVEN** the Swift files below `Sources`
- **WHEN** they are searched for text in quotation marks that contains a number of the form `x.y.z`
- **THEN** the only one is in `Version.swift`
