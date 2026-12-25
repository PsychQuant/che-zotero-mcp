## MODIFIED Requirements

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
