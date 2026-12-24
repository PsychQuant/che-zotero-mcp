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
