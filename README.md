# che-zotero-mcp

A **macOS-native** MCP server for Zotero, built in Swift. Connect your research library with AI assistants — keyword search, semantic search, academic literature discovery, citation tracking — all running locally on Apple Silicon.

Inspired by [54yyyu/zotero-mcp](https://github.com/54yyyu/zotero-mcp) (Python), reimagined as a native macOS application.

## Why a Native Rewrite?

| | [zotero-mcp](https://github.com/54yyyu/zotero-mcp) (Python) | **che-zotero-mcp** (Swift) |
|---|---|---|
| **Language** | Python | Swift |
| **Embedding** | sentence-transformers (PyTorch) | MLXEmbedders (Apple MLX framework) |
| **Default model** | all-MiniLM-L6-v2 (English only, 384-dim) | BAAI/bge-m3 (multilingual, 1024-dim) |
| **Vector DB** | ChromaDB (separate process) | In-memory + Accelerate.framework + SQLite persistence |
| **Zotero access** | pyzotero HTTP client + SQLite | Direct SQLite (read-only) |
| **Dependencies** | ~12 packages (chromadb, torch, openai, etc.) | 2 Swift packages (MCP SDK, MLX) |
| **Runtime** | Python + pip/uv | Single compiled binary |
| **GPU acceleration** | CUDA / CPU fallback | Apple Silicon GPU (Metal) |
| **External services** | Optional (OpenAI, Gemini for embeddings) | OpenAlex for academic search (free, no API key) |
| **Platforms** | Cross-platform | macOS only (Apple Silicon) |

### Key Differences

- **Zero Python dependency** — no pip, no venv, no PyTorch. One binary, runs immediately.
- **Apple Silicon native** — MLX runs embeddings directly on the GPU/Neural Engine via Metal, not through PyTorch.
- **No vector database** — at typical library sizes (<100K papers), brute-force cosine similarity via `Accelerate.framework` (cblas/vDSP) is fast enough. No ChromaDB overhead.
- **Academic search** — integrated OpenAlex API (250M+ papers) for external literature discovery and citation tracking.

## Features

- **Keyword search** — search by title, creator, tags via Zotero's local SQLite
- **Semantic search** — find papers by meaning using MLX embeddings (local, no API key)
- **Academic search** — search external literature, get paper metadata, track citations (OpenAlex)
- **ORCID import** — fetch publications from ORCID, batch import to Zotero with dedup
- **Universal DOI resolution** — cascading resolver covering all 12 DOI Registration Agencies
- **Write operations** — create collections, add items by DOI, manage library (Zotero Web API)
- **Notes & annotations** — read item notes and PDF highlights/comments
- **Metadata retrieval** — get full bibliographic info, DOI lookup, attachment paths
- **Collections & tags** — browse library structure
- **Persistent embeddings** — semantic search index survives server restarts

## Architecture

```
┌─────────────────────────────────────┐
│  Zotero SQLite (read-only)          │
│  ~/Zotero/zotero.sqlite            │
└──────────────┬──────────────────────┘
               │
       ┌───────┴────────┐
       │                │
  Keyword Search   Semantic Search
  (SQL queries)    (MLXEmbedders on Apple Silicon GPU)
       │                │
       │           Accelerate.framework
       │           (vDSP cosine similarity)
       │                │
       │           SQLite Persistence
       │           (~/.che-zotero-mcp/embeddings.sqlite)
       │                │
       └───────┬────────┘
               │
         MCP Server (stdio)
               │
       ┌───────┴────────┐
       │                │
  Zotero Tools     Academic Tools
  (10 tools)       (5 tools, OpenAlex API)
```

## Dependencies

- [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk) — MCP protocol
- [MLXEmbedders](https://github.com/ml-explore/mlx-swift-lm) — local embedding on Apple Silicon
- [OpenAlex API](https://openalex.org) — academic literature search (free, no API key)

## Installation

Download `CheZoteroMCP` and `mlx.metallib` from the [latest release](https://github.com/PsychQuant/che-zotero-mcp/releases/latest) into the same folder, for example `~/bin`. Semantic search needs the second file. It does not work in version 1.18.0 and earlier ([#35](https://github.com/PsychQuant/che-zotero-mcp/issues/35)).

### Claude Code CLI

```bash
# Read-only mode (no API key needed)
claude mcp add --scope user --transport stdio che-zotero-mcp -- ~/bin/CheZoteroMCP

# Read + Write mode (with Zotero API key for creating items/collections)
claude mcp add --scope user --transport stdio -e ZOTERO_API_KEY=your_key che-zotero-mcp -- ~/bin/CheZoteroMCP
```

Get your Zotero API key at: https://www.zotero.org/settings/keys/new (enable library read/write access)

## Building from Source

Needs Swift 6.2.3 or later: the locked dependencies do not build with older versions.

```bash
git clone https://github.com/PsychQuant/che-zotero-mcp.git
cd che-zotero-mcp
swift build
swift build --show-bin-path   # the folder that contains CheZoteroMCP
```

`Package.resolved` is in the repository, so every clone uses the same dependency versions. `mlx-swift-lm` and `mlx-swift` have to match; change their versions together.

**Metal shaders**: Swift 6.4 also compiles MLX's Metal shaders. If `swift build` stops at `CompileMetalFile`, Apple's Metal Toolchain is probably missing. It is a separate download. Do one of these:

- Install it: `xcodebuild -downloadComponent MetalToolchain`
- Leave the shaders out: add `--build-system native` to `swift build` and `swift test`

Earlier Swift versions always leave the shaders out.

**Semantic search needs the shaders at run time.** A build without them starts and serves the other tools, but `zotero_build_index` and `zotero_semantic_search` need MLX's `mlx.metallib` file next to the binary. Without it, these two return an error. The MLX Swift README explains [how to build the shaders with Xcode](https://github.com/ml-explore/mlx-swift/blob/0.30.6/README.md#xcodebuild).

**Tests**: some tests in `swift test` read the Zotero library on your Mac or call online services ([#8](https://github.com/PsychQuant/che-zotero-mcp/issues/8)).

## Tools (50)

### Zotero Library — Read (14)

| Tool | Description |
|------|-------------|
| `zotero_list_groups` | List Zotero group libraries (name, groupID, item count) |
| `zotero_search` | Keyword search (title, creator, tags) |
| `zotero_get_my_publications` | List items in "My Publications" (local → Web API fallback) |
| `zotero_get_metadata` | Get detailed metadata for an item |
| `zotero_get_collections` | List all collections |
| `zotero_get_tags` | List all tags |
| `zotero_get_recent` | Get recently added items |
| `zotero_semantic_search` | Semantic search via MLX embeddings |
| `zotero_build_index` | Build/rebuild the embedding index (persisted to disk) |
| `zotero_get_items_in_collection` | List items in a specific collection |
| `zotero_search_by_doi` | Find item by DOI |
| `zotero_get_attachments` | Get PDF attachment paths |
| `zotero_get_notes` | Get notes attached to an item (plain text) |
| `zotero_get_annotations` | Get PDF annotations (highlights, comments) |

> **Group library support**: Most read/write tools accept an optional `group_id` parameter. Use `zotero_list_groups` to discover available groups, then pass `group_id` to search, browse, or write to a specific group library. Omit `group_id` to use your personal library (default).

### Zotero Library — Write (10, requires `ZOTERO_API_KEY`)

| Tool | Description |
|------|-------------|
| `zotero_create_collection` | Create a new collection (idempotent) |
| `zotero_add_item_by_doi` | Add paper by DOI (auto-fills from OpenAlex, idempotent). The first check for a DOI after the server starts reads all items of the library |
| `zotero_create_item` | Create item with explicit fields (idempotent if DOI provided) |
| `zotero_add_to_collection` | Add existing item to a collection |
| `zotero_delete_item` | Delete an item by key |
| `zotero_add_attachment` | Upload local file (PDF, EPUB, etc.) as attachment via Web API file upload |
| `zotero_delete_collection` | Delete a collection container (items inside preserved) |
| `zotero_normalize_titles` | Batch Title Case → sentence case with proper noun preservation (dry_run supported) |
| `zotero_set_in_my_publications` | Add/remove items from "My Publications" (`inPublications` flag) |
| `zotero_find_duplicates` | Detect and merge duplicate items (scan → confirm → merge workflow) |

### Academic Search & Analysis (6)

| Tool | Description |
|------|-------------|
| `academic_search` | Search external literature (OpenAlex, 250M+ papers) |
| `academic_lookup_doi` | Get full paper metadata by DOI |
| `academic_get_citations` | Forward citation tracking |
| `academic_get_references` | Backward reference tracking |
| `academic_search_author` | Search papers by author (ORCID > Author ID > name) |
| `academic_compare_papers` | 11-dimension similarity vector (semantic, bib coupling, Adamic-Adar, RA, HPI, HDI, co-citation, author, venue, tags, shortest path) |

### Publication Import & Reference Resolution (3)

| Tool | Description |
|------|-------------|
| `orcid_get_publications` | Fetch public publications from an ORCID ID |
| `import_publications_to_zotero` | Batch import from ORCID, OpenAlex, DOI list, or reference metadata (dry-run supported) |
| `resolve_references` | Resolve partial reference metadata (title, authors, year, ISSN) to DOIs via CrossRef + OpenAlex |

DOI resolution uses credibility-first cascading fallback: doi.org (publisher-submitted) → Crossref REST API → OpenAlex (aggregated) → Airiti DOI (regional), covering all 12 global DOI Registration Agencies.

#### CV / Bibliography Import

Import publications from CVs, reference lists, or any unstructured source:

```
AI reads CV PDF → extracts references → import_publications_to_zotero(source='references', references=[...])
```

- **Has DOI** → imported with full metadata (abstract, citations, etc.)
- **No DOI but has title+author** → CrossRef/OpenAlex reverse lookup finds the DOI
- **Truly no DOI** → created from raw metadata (title, authors, year, journal)
- **Ambiguous matches** → skipped with suggestions for manual disambiguation

`resolve_references` can be used standalone for preview before importing. `import_publications_to_zotero(source='references')` combines resolve + import in one call.

### Citation Formatting (1)

| Tool | Description |
|------|-------------|
| `zotero_to_apa` | Convert items to APA 7th Edition text (reference / citation / reference_list) |

All three input modes supported: single `item_key`, multiple `item_keys`, or entire `collection_key`.

> **biblatex-apa .bib export**: Use [`che-biblatex-mcp`](https://github.com/kiki830621/che-biblatex-mcp) (`bib_normalize`) for .bib file management and APA format normalization.

### Config (2)

| Tool | Description |
|------|-------------|
| `zotero_set_config` | Store persistent key-value config (e.g. `my.orcid`, `researchers.advisor.name`) |
| `zotero_get_config` | Read config values (single key or all) |

Config is stored at `~/.che-zotero-mcp/config.json` and persists across server restarts. AI assistants can read stored values via `zotero_get_config` and pass them explicitly to other tools.

### Graph Engine — Knowledge Graph (13)

| Tool | Description |
|------|-------------|
| `graph_import_from_zotero` | Import Zotero library into graph (deduplicates authors/journals, accumulates co-author weights) |
| `graph_stats` | Graph statistics: node/edge counts by type, top nodes by degree |
| `graph_add_node` | Create a node (Researcher, Paper, Institution, Journal) |
| `graph_add_edge` | Create an edge (AUTHORED, CO_AUTHOR, PUBLISHED_IN, AFFILIATED_WITH, CITES, ADVISOR_OF) |
| `graph_remove_node` | Remove a node and all its edges |
| `graph_remove_edge` | Remove an edge |
| `graph_save` | Persist graph to binary file (`~/.che-zotero-mcp/graph.bin`) |
| `graph_neighbors` | Find neighbors with optional edge type and direction filters |
| `graph_shortest_path` | BFS shortest path between two nodes |
| `graph_co_author_stats` | Co-author analysis with shared paper counts |
| `graph_citation_network` | Recursive citation tree (references + cited-by) |
| `graph_community` | BFS community detection with configurable hop limit |
| `graph_query` | Simplified Cypher query (MATCH/WHERE/RETURN) |

Graph data persists to `~/.che-zotero-mcp/graph.bin` using a custom binary format with string table deduplication. Auto-loaded on server start.

### Tool Disambiguation Guide

All tool descriptions include scope tags (`[YOUR LIBRARY]`, `[EXTERNAL DATABASE]`, `[BRIDGE]`, `[WRITE]`) and cross-references to prevent AI from picking the wrong tool.

**Common ambiguous requests and correct tool selection:**

| User says | Intent | Correct Tool | NOT this |
|-----------|--------|-------------|----------|
| "Do I have this paper?" | Check existing library | `zotero_search` / `zotero_search_by_doi` | ~~academic_search~~ |
| "Find papers about X" | Discover new research | `academic_search` | ~~zotero_search~~ |
| "What is DOI 10.xxx?" | Look up paper info | `academic_lookup_doi` | ~~zotero_search_by_doi~~ |
| "Is this DOI in my library?" | Check if saved | `zotero_search_by_doi` | ~~academic_lookup_doi~~ |
| "Save this paper" | Add to Zotero | `zotero_add_item_by_doi` | ~~academic_lookup_doi~~ |
| "Papers by Dr. Smith" | Author exploration | `academic_search_author` | ~~zotero_search~~ |
| "What did I read about X?" | Recall from library | `zotero_semantic_search` | ~~academic_search~~ |

## Data Sources

Each tool connects to one of three data sources. Understanding this helps troubleshoot issues like `database is locked`.

| Data Source | Connection | Requires | Failure Mode |
|---|---|---|---|
| **Local SQLite** | `~/Zotero/zotero.sqlite` (read-only) | Zotero installed | `database is locked` when Zotero is syncing/writing |
| **Zotero Web API** | `api.zotero.org` | `ZOTERO_API_KEY` + internet | Network errors, auth failures |
| **OpenAlex API** | `api.openalex.org` | Internet (no API key) | Network errors, rate limits |

### Tools by data source

| Tool | Source | Notes |
|------|--------|-------|
| `zotero_get_my_publications` | Local SQLite → Zotero Web API | Auto-fallback when DB locked |
| `zotero_search` | Local SQLite | |
| `zotero_get_metadata` | Local SQLite | |
| `zotero_get_collections` | Local SQLite | |
| `zotero_get_tags` | Local SQLite | |
| `zotero_get_recent` | Local SQLite | |
| `zotero_get_items_in_collection` | Local SQLite | |
| `zotero_search_by_doi` | Local SQLite | |
| `zotero_get_attachments` | Local SQLite | Returns local file paths |
| `zotero_get_notes` | Local SQLite | |
| `zotero_get_annotations` | Local SQLite | |
| `zotero_semantic_search` | Local SQLite + in-memory index | Run `zotero_build_index` first. The first run downloads the model (1.2 GB) to `~/Documents/huggingface`. After a start of the server, the first build, or the first search of an index, loads it, which takes 1.3 GB of memory, 2 GB with long abstracts |
| `zotero_build_index` | Local SQLite → local embeddings | Uses MLX on Apple Silicon GPU |
| `zotero_create_collection` | Zotero Web API | Requires `ZOTERO_API_KEY` |
| `zotero_add_item_by_doi` | Zotero Web API + OpenAlex | Metadata from OpenAlex, writes via API |
| `zotero_create_item` | Zotero Web API | Requires `ZOTERO_API_KEY` |
| `zotero_add_to_collection` | Zotero Web API | Requires `ZOTERO_API_KEY` |
| `zotero_add_attachment` | Zotero Web API + S3 | Upload local files as attachments |
| `zotero_delete_item` | Zotero Web API | Requires `ZOTERO_API_KEY` |
| `zotero_delete_collection` | Zotero Web API | Requires `ZOTERO_API_KEY` |
| `academic_search` | OpenAlex API | 250M+ papers, free |
| `academic_lookup_doi` | OpenAlex API | Lookup by DOI |
| `academic_get_citations` | OpenAlex API | Forward citations |
| `academic_get_references` | OpenAlex API | Backward references |
| `academic_search_author` | OpenAlex API | Search by author name |
| `orcid_get_publications` | ORCID API | Public publications |
| `import_publications_to_zotero` | CrossRef + OpenAlex + Zotero Web API | Batch import with dedup; source='references' adds CrossRef reverse lookup |
| `resolve_references` | CrossRef + OpenAlex + PubMed | Reverse lookup: metadata → DOI |
| `academic_compare_papers` | OpenAlex API + Local SQLite | Graph metrics + embeddings |
| `zotero_to_apa` | Local SQLite | Converts items to APA 7 formatted text |
| `zotero_normalize_titles` | Local SQLite + Zotero Web API | Reads local, writes via API |
| `zotero_find_duplicates` | Local SQLite + Zotero Web API | Scan reads local; merge reads and writes via API, after a check of the local database (see below) |
| `zotero_set_config` | Local file | `~/.che-zotero-mcp/config.json` |
| `zotero_get_config` | Local file | `~/.che-zotero-mcp/config.json` |

### Before you merge duplicates

Let Zotero sync, then quit Zotero, then merge. Zotero locks its database while it is open, and the merge stops when it cannot read it.

The server does not know what Zotero has not synced yet, and a merge could lose it. So the merge looks in the database of every Zotero profile of your user account, and stops when a duplicate has unsynced attachments or notes or when the item to keep has unsynced changes. It finds the databases through Zotero's own settings, so it also checks a data folder other than `~/Zotero` (the other tools still read `~/Zotero`), and it stops when it cannot tell which folder a profile uses. Remove a profile that you no longer use in the profile manager of Zotero.

It cannot see these. Take care of them yourself:

- changes on another computer, or in another user account of this one, that are not synced yet
- something that you put into My Publications in Zotero and that is not synced yet, or that another program puts there while the merge is running
- a data folder or a profile that is only given with `-datadir` or `-profile` when Zotero is started

The kept item gets the tags, collections, attachments and notes of the duplicates, and every field, the creators, the related items and the lines of Extra that it does not have. Where it has another value, its own stays and the result lists the value of the duplicate, which is deleted after that.

When the kept item cannot have a field of a duplicate, for example the ISBN of a conference paper on a journal article, or the author of an article on a presentation, the merge stops before it writes anything. The error lists these values, and everything else that is lost when you name these fields in `drop_fields`: a named field is left out for every duplicate.

The merge also stops when something is in My Publications, which is public: one of the items, an attachment or a note below one, or an image or annotation in those, in the trash or not. It does the same when the server gives no clear answer about that. The error lists what is there, the values that would be written and what would be moved. Then either take what is listed out of My Publications, or merge with `allow_my_publications: true`. Agree to that only when others may see everything that the kept item has after the merge, what it had before included, and everything that is moved to it.

The merge puts nothing into My Publications. A duplicate that is there is deleted, so it is not there any more. When the kept item is not there either, it does not take that place: put it there after the merge with `zotero_set_in_my_publications` if you want that.

### Common issues

- **`database is locked`** — Zotero desktop is actively writing to SQLite (e.g., syncing, importing). Wait for sync to complete, or briefly close Zotero.
- **Write tools return auth error** — `ZOTERO_API_KEY` not set or expired. Get a new key at https://www.zotero.org/settings/keys/new.
- **Local reads return empty** — MCP may have reconnected and lost the SQLite path. Run `/mcp` to reconnect.

## Requirements

- macOS 15+ (1.19.0 is the last version for macOS 14)
- Zotero 7+ installed locally
- Apple Silicon Mac (M1/M2/M3/M4/M5)
- To build from source: Swift 6.2.3 or later

## Version History

| Version | Changes |
|---------|---------|
| v2.0.0 | macOS 15 is required. An idle server no longer wakes up, and MCP 2026-07-28 is served next to the older versions. |
| v1.19.0 | Two tools that read the library at the same time no longer end the server, which often happened in 1.18.0 and earlier; semantic search works on a new installation, and after a restart without building the index again. Build the index once after this update. |
| v1.18.0 | Safer merging: `zotero_find_duplicates` moves attachments and notes to the kept item before it deletes a duplicate, and stops when a duplicate has attachments or notes, or the item to keep has changes, that Zotero has not synced; the kept item gets everything that it lacks, and the merge asks before content is lost (`drop_fields`) or can become public (`allow_my_publications`); creating a collection or an item finds the one that exists already, and creates nothing when it cannot check; writes start from the server's current data; `--version` |
| v1.17.1 | Author search UX: `academic_search_author` and `orcid_get_publications` now suggest creating a Zotero collection and batch-importing papers |
| v1.17.0 | Embedded graph engine: 13 new tools for researcher network analysis — `graph_import_from_zotero`, `graph_query` (Cypher), shortest path, co-author stats, citation network, community detection. Binary persistence with custom format. 50 tools total. |
| v1.16.0 | Reference resolution and CV import: `resolve_references` (reverse DOI lookup via CrossRef + OpenAlex + PubMed), `import_publications_to_zotero(source='references')` for one-call CV/bibliography import |
| v1.14.0 | Remove `zotero_to_biblatex_apa` — biblatex-apa .bib export moved to `che-biblatex-mcp` (`bib_normalize`) for proper LaTeX-aware parsing |
| v1.13.0 | Crossref REST API fallback for DOI resolution — fixes IEEE/ACM papers returning "not found"; cascade: doi.org → Crossref → OpenAlex → Airiti |
| v1.12.0 | My Publications management: `zotero_set_in_my_publications` — add/remove items from Zotero's built-in "My Publications" via `inPublications` flag |
| v1.11.0 | Group library support: `zotero_list_groups` + optional `group_id` parameter on all read/write tools (local SQLite + Web API) |
| v1.10.0 | File attachment upload: `zotero_add_attachment` — upload local PDF/EPUB/images to Zotero cloud via Web API file upload flow |
| v1.9.0 | Duplicate detection and merge: `zotero_find_duplicates` (scan → confirm → merge), 3-tier confidence (DOI/title+author/title-only), intelligent primary selection |
| v1.8.0 | Title normalization: `zotero_normalize_titles` (batch Title Case → sentence case), proper noun list (~500 terms), sentence case detection heuristic, enhanced `protectProperNouns` |
| v1.7.0 | Citation formatting: `zotero_to_biblatex_apa` (biblatex-apa .bib), `zotero_to_apa` (APA 7 text). All Zotero fields exposed. |
| v1.6.0 | 11-dimension similarity vector with graph-theoretic metrics, `zotero_delete_collection`, co-citation bug fix |
| v1.5.0 | Config system (`zotero_set_config`/`zotero_get_config`) |
| v1.4.0 | `zotero_get_my_publications` with local→web fallback |
| v1.3.3 | `academic_search_author` supports ORCID/Author ID/name (3 identifier types) |
| v1.3.2 | Credibility-first DOI resolution, rename `academic_get_paper` → `academic_lookup_doi` |
| v1.3.0 | Write idempotency, `zotero_delete_item` |
| v1.2.0 | ORCID integration, universal DOI resolver, batch import |
| v1.1.0 | Zotero Web API write tools, notes & annotations |
| v1.0.0 | Academic search (OpenAlex), embedding persistence, enhanced Zotero tools |
| v0.1.0 | Initial release — keyword search, semantic search, basic Zotero tools |

## Acknowledgments

- [54yyyu/zotero-mcp](https://github.com/54yyyu/zotero-mcp) — the original Python implementation that inspired this project
- [VecturaKit](https://github.com/Apurer/vecturakit) — reference for MLXEmbedders + hybrid search in Swift
- [MLXEmbedders](https://github.com/ml-explore/mlx-swift-lm) — Apple's official Swift embedding models
- [OpenAlex](https://openalex.org) — free and open academic metadata catalog

## License

MIT
