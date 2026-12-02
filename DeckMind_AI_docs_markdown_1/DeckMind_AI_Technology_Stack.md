# DeckMind AI Technology Stack

Oct 31, 2026 · @זיו קורולקר

DeckMind AI is built in Python and TypeScript: a React + TypeScript frontend, a FastAPI backend, PostgreSQL 16+ with the pgvector extension as the single relational database, and a Python ML stack (scikit-learn, gensim, LightGBM, PyTorch) tracked in MLflow. Every component of the architecture maps to one row below.

**Updated 4 Nov 2026 with the team's research.** The ML research adds a denoising autoencoder (PyTorch) as the main deck-completion model, LightGCN as a stretch goal, and the `hdbscan` library for assigning a new deck to an existing archetype cluster. The data research names the data sources and their access methods (new section below) and adds the Hugging Face `datasets` library to the ETL.

## Stack at a glance

| Layer (architecture lane) | Main choice | Role in DeckMind AI |
| --- | --- | --- |
| Client (lane 1) | React + TypeScript, built with Vite | Deck builder, recommendations, analysis, meta explorer, admin console |
| Backend API (lane 2) | Python 3.12 + FastAPI | REST API, business logic, legality rules, in-process recommendation engine |
| Database (lane 3) | PostgreSQL 16+ with pgvector | Single relational system of record, including learned vectors and nearest-neighbour search |
| Queue and cache (lane 3) | Redis + RQ | Background jobs between API and worker; short-lived cache |
| File storage (lane 3) | S3-compatible object storage | Re-hosted card images, model files, training snapshots |
| Data ingestion (lane 4) | Python worker: httpx, Pydantic, pandera, RapidFuzz, APScheduler | Pull, validate, clean and load card, ban-list and deck data |
| ML and clustering (lane 4) | scikit-learn, umap-learn, gensim, sentence-transformers, LightGBM, PyTorch, igraph + leidenalg, OR-Tools, SHAP | Embeddings, clustering, ranking, constrained selection, explanations |
| Experiment tracking (lane 4) | MLflow | Reproducible experiments and model versions |
| Delivery (all lanes) | Git + GitHub, GitHub Actions, Docker Compose | Version control, CI, one-command local stack |

## Programming languages

Two languages cover the whole project, so each teammate needs at most two toolchains. Python 3.12 is chosen over newer releases because every ML library below supports it.

| Language | Version | Used for |
| --- | --- | --- |
| Python | 3.12 | Backend API, recommendation engine, ETL worker, ML training, notebooks |
| TypeScript | 5.x | Frontend app; API types generated from the backend's OpenAPI schema |
| SQL (PostgreSQL dialect) | PostgreSQL 16+ | Schema, migrations, views, analytics queries, vector search |
| HTML / CSS (Tailwind) | — | Page structure and styling |

## Frontend

A single-page app in React; the backend serves only JSON.

| Tool | Purpose in DeckMind AI |
| --- | --- |
| React 19 + TypeScript | UI components and pages |
| Vite | Dev server and production build |
| React Router | Pages: builder, recommendations, analysis, meta explorer, collection, admin |
| TanStack Query | Server data fetching, caching, loading and error states |
| Zustand | State of the deck being edited (main / extra / side, locked cards) |
| Tailwind CSS + shadcn/ui (Radix) | Styling and accessible components (dialogs, menus, tabs) |
| dnd-kit | Drag-and-drop cards between deck sections |
| Apache ECharts | Charts and the 2-D cluster map of decks (scatter), meta trends |
| Cytoscape.js | Card network view (packages from community detection) |
| openapi-typescript | Generates TypeScript types from the FastAPI schema, so frontend and backend stay in sync |
| Vitest + React Testing Library | Unit and component tests |
| Playwright | End-to-end tests of the demo flows |

## Backend and API

FastAPI is chosen over Django and Node/Express because it is Python (the same language as the ML code, so the engine runs in-process), validates every request with Pydantic, and generates OpenAPI documentation automatically.

| Tool | Purpose in DeckMind AI |
| --- | --- |
| FastAPI + Uvicorn | REST API server, async request handling, auto docs at `/docs` |
| Pydantic v2 | Request/response schemas and validation; also reused by the ETL validators |
| SQLAlchemy 2.0 | ORM and query building (repositories in the data access layer) |
| psycopg 3 | PostgreSQL driver with connection pooling |
| pgvector (Python package) | Vector column type and distance operators in SQLAlchemy |
| Alembic | Versioned schema migrations, reproducible database setup |
| PyJWT + argon2-cffi | JWT access tokens; Argon2id password hashing |
| slowapi | Rate limiting per user / IP |
| RQ (Redis Queue) | Enqueue background jobs (imports, training) from the API |
| pytest + httpx test client | Unit and API tests |

## Database: relational PostgreSQL with pgvector

**Decision: one relational database, PostgreSQL 16 or newer, with the pgvector extension.** The full schema (30 tables in 6 domains) is in the companion doc `DeckMind_AI_Database_Design.md`.

Why relational fits this data:

- The core data is many-to-many with rules attached: decks contain cards with quantities and sections, cards appear in sets and on ban lists that change by date. Foreign keys and CHECK constraints enforce "max 3 copies" and "every deck card is a real card" inside the database itself.
- The analysis is aggregation and joins (inclusion rates per ban-list period, card pairs, legality), which SQL does natively.
- JSONB columns hold the semi-structured parts (raw API payloads, model hyperparameters, explanation evidence), so we keep document flexibility where it is needed.
- pgvector stores the learned card and deck vectors next to the card data, with HNSW indexes for nearest-neighbour search. One query can find similar cards and filter them by ban status and the user's rules at the same time.
- Both candidate hosts below offer PostgreSQL with pgvector.

| Option | Strength | Weakness for DeckMind AI | Verdict |
| --- | --- | --- | --- |
| PostgreSQL + pgvector | Integrity constraints, joins, aggregation, JSONB and vectors in one system | Graph algorithms run in Python, not in the database | **Chosen** |
| MongoDB (document) | Flexible JSON documents | Deck-card and ban-list relations become duplicated or manual; weaker integrity checks; the pillar asks for keys and constraints | Rejected |
| Neo4j (graph) | Natural for the card co-occurrence graph | A second system to run; most data is still tabular | Rejected; the graph is built in Python (igraph) from SQL |
| Separate vector DB (Qdrant, Pinecone) | Specialised vector search | Extra service; vectors separated from the card metadata they must be filtered by | Rejected; pgvector is enough at our scale |

Supporting stores:

| Store | Tool | Holds |
| --- | --- | --- |
| Queue and cache | Redis | RQ job queue; cached card search and recent results |
| Files | S3-compatible object storage (Supabase Storage or Cloudflare R2; MinIO locally) | Card images downloaded once, model files, Parquet snapshots |
| Database tooling | DBeaver or pgAdmin; dbdiagram.io for the ERD | Inspecting data, drawing the schema diagram |

## Data ingestion (ETL)

The worker runs in its own container and is the only part that calls external sources.

| Tool | Purpose in DeckMind AI |
| --- | --- |
| httpx | HTTP client for the YGOPRODeck and YGOResources APIs and deck sources, with timeouts |
| tenacity | Retry with exponential backoff on failed calls |
| APScheduler (or rq-scheduler) | Daily card-version check, weekly deck import |
| Hugging Face `datasets` | Load the yugioh-decks corpus (after its licence check) |
| Own `.ydk` parser | Read Main, Extra and Side sections of `.ydk` files from users and archives |
| Pydantic + pandera | Validate single records (Pydantic) and whole data frames (pandera) |
| pandas | Tabular cleaning and bulk transforms |
| RapidFuzz | Fuzzy matching of misspelled card names in decklists to canonical cards; near-duplicate deck detection |
| BeautifulSoup | Only if a confirmed deck source has no API and its terms allow it |
| PostgreSQL `COPY` / `INSERT … ON CONFLICT` | Fast bulk loading and idempotent upserts |

The YGOPRODeck API v7 allows 20 requests per second and blocks access for an hour when exceeded. It asks clients to store data locally and to download images once rather than hotlink them, which is why images are re-hosted in object storage.

## Data sources and APIs

Card data is easy to get; a large, high-quality, legally usable set of competitive decks is the main challenge. No public API offers a bulk download of all decks, so the stack combines several sources. Each one goes through a terms-of-use review before the ETL may load it.

| Source | Access | Used for |
| --- | --- | --- |
| [YGOPRODeck API v7](https://app.ygoprodeck.com/api-guide/) | REST API (`cardinfo.php`, search by id, name, archetype) with caching and rate limiting | Main card catalog and ban status |
| [Hugging Face yugioh-decks](https://huggingface.co/datasets/feregrino/yugioh-decks) | `datasets` library / file download | Initial deck corpus, after quality and licence checks |
| [Konami YCS decklists](https://yugiohblog.konami.com/2026/ycs/ycs-houston-advanced-main-event-top-32-deck-lists/) | Official coverage pages | Verified competitive sample for comparison |
| [YGOPRODeck tournament archive](https://ygoprodeck.com/tournaments/) | Web archive | Tournament context, decklists and trends |
| [YGOResources API](https://db.ygoresources.com/about/api) | REST API | Supplementary card data and rulings, cross-checks |
| [Konami Forbidden & Limited List](https://www.yugioh-card.com/en/limited/) and [official rulebook](https://img.yugioh-card.com/ygo_cms/ygo/all/uploads/Rulebook_v9_en.pdf) | Official pages | Ban lists by format and date; deck-building rules |
| User `.ydk` files ([format notes](https://github.com/jacksonrayhamilton/ydk-mode)) | Upload in the app, or manual entry | The decks players want completed |

## Machine learning and clustering

The stack goes beyond frequency and co-occurrence counts, as the lecturer asked: co-occurrence (lift, NPMI) is only the baseline and one ranking signal. Training code and inference code share one package, `deckmind_ml`.

| Library | Used for | Pipeline step |
| --- | --- | --- |
| pandas, NumPy, SciPy (sparse) | Deck × card matrix; baselines: card frequency within the archetype, co-occurrence and Jaccard | Features / baseline |
| gensim (Word2Vec) | Item2Vec card embeddings: a deck is a "sentence", a card a "word" (skip-gram) | Embed |
| sentence-transformers (e.g. all-MiniLM-L6-v2, 384-dim) | Embeddings of card effect text; cold start for new cards | Embed |
| PyTorch | Denoising autoencoder: masks cards in a binary deck vector and learns to rebuild it, so a partial deck in gives completion scores out. The main advanced model | Train / candidates |
| PyTorch Geometric | Stretch goal: LightGCN on the deck–card bipartite graph, if data volume and time allow | Train / candidates |
| umap-learn | Reduce vectors before clustering; 2-D map for the meta explorer | Cluster |
| hdbscan | Deck clustering without a fixed number of clusters; experimental decks become noise; `approximate_predict` assigns a new deck to an existing cluster (two-stage retrieval) | Cluster / online step 2 |
| scikit-learn (1.3+) | K-Means, agglomerative clustering, Gaussian mixtures for comparison; silhouette, Davies–Bouldin, ARI, NMI | Cluster / evaluate |
| python-igraph + leidenalg; networkx (Louvain) | Community detection on the card graph → engines of a few cards that work as one unit | Cluster |
| LightGBM (LambdaRank) | Learning-to-rank over all candidate signals | Train ranker |
| OR-Tools (CP-SAT) | Pick the best legal set under deck size, copies, locked cards and budget | Select (online) |
| SHAP | Per-card feature contributions for explanations | Explain (online) |
| MLflow | Track experiments, metrics and model files; model registry | Register |
| Optuna (optional) | Hyperparameter search | Train |
| Jupyter, matplotlib, seaborn | Exploration and figures for the report | Analysis |

Evaluation uses the same tools: hide cards from held-out tournament decks (split by date, with near-identical decks kept on the same side), then measure Recall@K, NDCG@K and MRR, plus the share of legal recommendations, against the frequency and co-occurrence baselines. Advanced models count only if they beat those baselines. Co-occurrence shows a pattern in the data; it does not prove synergy or a higher win rate.

## Tooling, testing and DevOps

| Tool | Purpose |
| --- | --- |
| Git + GitHub (Projects board) | Version control, code review, task tracking |
| GitHub Actions | CI on every push: lint, type checks, tests, build |
| Docker + Docker Compose | Whole stack locally with one command; same images for hosting |
| Ruff + mypy | Python linting/formatting and type checking |
| ESLint + Prettier | TypeScript linting and formatting |
| pre-commit | Runs the linters before each commit |
| pytest, Vitest, Playwright | Backend, frontend and end-to-end tests |
| Sentry (optional) | Error tracking in the hosted demo |
| Figma | UI wireframes before building screens |
| VS Code | Shared editor setup (recommended extensions in the repo) |

Exact package versions are pinned in `requirements.txt` / `uv.lock` and `package-lock.json` when the repository is set up.

## Hosting

Development runs entirely in Docker Compose. For the hosted demo these are candidates, to be decided with the lecturer (free tiers and their limits change, so check them when choosing).

| Component | Local (Docker Compose) | Hosted candidate |
| --- | --- | --- |
| Frontend | Vite dev server | Vercel or Netlify |
| API + worker | Python containers | Render or Railway |
| PostgreSQL + pgvector | `pgvector/pgvector` image | Supabase or Neon |
| Redis | `redis` image | Upstash or the API host's Redis add-on |
| Object storage | MinIO | Supabase Storage or Cloudflare R2 |
| MLflow | MLflow container (tracking data in PostgreSQL) | Same container on the API host, or run locally only |

Secrets (database URL, JWT signing key, storage keys) are environment variables on every host and never committed.

## Sources

- [YGOPRODeck API guide](https://app.ygoprodeck.com/api-guide/) — endpoints, 20 requests/second limit, local storage and image rules
- Data sources listed in the section above (Hugging Face yugioh-decks, Konami YCS decklists, YGOPRODeck tournament archive, YGOResources API, Konami Forbidden & Limited List and rulebook, `.ydk` format notes)
- Barkan & Koenigstein (2016), Item2Vec: neural item embedding for collaborative filtering, IEEE MLSP — [doi:10.1109/MLSP.2016.7738886](https://doi.org/10.1109/MLSP.2016.7738886)
- He et al. (2020), LightGCN, ACM SIGIR — [doi:10.1145/3397271.3401063](https://doi.org/10.1145/3397271.3401063)
- Campello, Moulavi & Zimek (2013), density-based clustering based on hierarchical density estimates (HDBSCAN), PAKDD — [doi:10.1007/978-3-642-37456-2_14](https://doi.org/10.1007/978-3-642-37456-2_14)
- McInnes, Healy & Astels (2017), hdbscan, Journal of Open Source Software — [doi:10.21105/joss.00205](https://doi.org/10.21105/joss.00205)
- Final\_Project\_Guidelines\_2026 — the three required pillars and integration
- DeckMind AI project proposal, the lecturer's feedback, and the team's research files: *DeckMind AI Research Summary* (data and market) and *DeckMind AI Clustering Research* (ML and clustering)
- Companion files: `DeckMind_AI_Architecture.md` (diagram and flows) and `DeckMind_AI_Database_Design.md` (schema)
