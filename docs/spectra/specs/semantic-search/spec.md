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

The vector of a text SHALL be the output of bge-m3 for the first token, with length 1. The position of the first token SHALL be 2 and that of each next one 1 more, as in all XLM-RoBERTa models. Of a text with more than 8192 tokens, for which the model has no positions, the first 8191 tokens and the last one SHALL be read.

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

The index SHALL keep the name of the model with each vector. Vectors of another model SHALL NOT be loaded, because they cannot be compared with those of this one; `zotero_semantic_search` then says that the index is empty and names `zotero_build_index`.

#### Scenario: The index was built with another model

- **WHEN** the server opens an index that names another model
- **THEN** it is empty until it is built again

##### Example: index of version 1.18.0

- **GIVEN** an index with one vector of `BAAI/bge-m3`
- **WHEN** the server opens it, adds an item and saves
- **THEN** it has no item before, and only the new one after it is opened again
