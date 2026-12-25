# semantic-search Specification

## Purpose

How the tools find papers in the local Zotero library by meaning: the model that turns a text into a vector, and the index of these vectors.

## Requirements

### Requirement: Semantic search finds papers by meaning

`zotero_build_index` SHALL make a vector for each item in the local Zotero database from its title, creators, abstract, tags and publication title, and `zotero_semantic_search` SHALL list the items whose vectors are most similar to that of the query. The first call downloads the model, `mlx-community/bge-m3-mlx-fp16`; no other set-up of the model SHALL be needed.

#### Scenario: A person asks for papers by meaning

- **WHEN** the index was built and a person searches for a meaning
- **THEN** the paper about it comes first, also when the query has none of its words or is in another language

##### Example: index and search in two languages

- **GIVEN** a library with a paper about tomato plants, one about Bayesian estimation of item response models, and one item with an abstract of 9000 words
- **WHEN** the index is built, and "statistics of test items" and "項目反應理論的貝氏估計" are searched
- **THEN** the index has 3 items and both searches list the paper about item response models first

---
### Requirement: A text becomes the vector that bge-m3 defines for it

The vector of a text SHALL be the output of bge-m3 for the first token, with length 1. The position of the first token SHALL be 2 and that of each next one 1 more, as in all XLM-RoBERTa models. Of a text with more than 8192 tokens, for which the model has no positions, the first 8191 tokens and the last one SHALL be read. The program and its library SHALL NOT offer another model, because this way of reading the output belongs to bge-m3.

#### Scenario: A text becomes a vector

- **WHEN** the server makes the vector of a text
- **THEN** its similarity to another one is what the authors of the model publish

##### Example: similarities that the authors of the model give

- **GIVEN** the two questions and the two answers in the description of `BAAI/bge-m3`
- **WHEN** their vectors are made
- **THEN** the similarities differ from 0.6265, 0.3477, 0.3499 and 0.6780 by at most 0.002, and each vector has length 1

##### Example: positions of a short text

- **GIVEN** a text of 4 tokens
- **WHEN** it is prepared for the model
- **THEN** the positions are 2, 3, 4 and 5

##### Example: text that is longer than the model reads

- **GIVEN** texts of 8192 and 8193 tokens
- **WHEN** they are prepared for the model
- **THEN** both have 8192 tokens, end with the closing token, and have the positions 2 to 8193

---
### Requirement: An index of another model is not used

The index SHALL keep the name of the model with each vector. Vectors of another model SHALL NOT be loaded, because they cannot be compared with those of this one; `zotero_semantic_search` SHALL then say which model the index was built with, and to run `zotero_build_index`.

#### Scenario: The index was built with another model

- **WHEN** the server opens an index that names another model
- **THEN** it is empty until it is built again

##### Example: index of version 1.18.0

- **GIVEN** an index with one vector of `BAAI/bge-m3`
- **WHEN** the server opens it, adds an item and saves
- **THEN** a search before that is an error that names `BAAI/bge-m3`, `mlx-community/bge-m3-mlx-fp16` and `zotero_build_index`, the index has no item before, and only the new one after it is opened again

---
### Requirement: The model is loaded when it is needed

The model takes more than 1 GB of memory, so the server SHALL NOT load it when it starts. The first `zotero_build_index`, or the first `zotero_semantic_search` that has an index to search, SHALL load it, and the later ones SHALL use the same one. Calls that need it at the same time SHALL wait for one and the same loading. When it cannot be loaded, each of these calls SHALL return an error with the reason, the stored index SHALL stay as it is, the other tools SHALL go on, and the next call that needs the model SHALL try again. When the reason is that MLX cannot use its GPU code, the error SHALL name `mlx.metallib` and where it belongs. An error of MLX SHALL NOT end the server.

#### Scenario: The model is needed

- **WHEN** a tool needs the model and it is not loaded
- **THEN** it is loaded once, or the tool says why not

##### Example: search after a restart

- **GIVEN** an index that another server has built and stored, and a new server whose first attempt to load the model fails
- **WHEN** a search is made, and then two at the same time
- **THEN** the first one is an error, the two others find the papers, and the model was loaded once for both

##### Example: several ask at once

- **GIVEN** a value whose first loading fails
- **WHEN** five ask for it at once, then five more, and then five more
- **THEN** the first five all get the error of one loading, and the others all get the value of a second one

##### Example: it cannot be loaded

- **GIVEN** a stored index, and a model that cannot be loaded because huggingface.co is not found
- **WHEN** the server starts, two searches are made one after the other, and the index is built
- **THEN** nothing is loaded at the start, each of the three calls tries once and returns an error with the reason, `zotero_search` works after each of them, and the stored index is as it was; when the reason is that MLX cannot load its metallib, the error names `mlx.metallib` and the folder of `CheZoteroMCP`

##### Example: without mlx.metallib

- **GIVEN** a build without the GPU code of MLX
- **WHEN** MLX is used for the first time, and again
- **THEN** both times the program goes on with an error that names the metallib

---
### Requirement: Building the index has a limit for its memory

The memory that the program keeps for later calculations SHALL be limited, whatever the lengths of the texts are, to 100 MB.

#### Scenario: The index is built

- **WHEN** the index is built from texts of many different lengths
- **THEN** the memory does not grow with their number

##### Example: texts of many lengths

- **GIVEN** 60 items with abstracts of 9 to 540 words, each of another length
- **WHEN** the index is built
- **THEN** the program takes less than 2 GB more than before, the model of 1.1 GB included
