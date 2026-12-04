# DeckMind AI Architecture

*DeckMind AI · Final project · Architecture & Database*

DeckMind AI is one web product built from five parts: a React client, a FastAPI backend that also runs the recommendation engine, a PostgreSQL database with pgvector, offline pipelines that ingest data and train models, and external data sources. The browser talks only to the backend (plus a CDN for card images). The offline pipelines fill the database and publish trained models into it; the backend reads those results to answer each request quickly.

**Status:** planning draft for the next lecturer meeting · **As of:** 4 Nov 2026 · **Includes:** the team's data & market research and ML & clustering research · **Companion files:** `DeckMind_AI_Technology_Stack.md`, `DeckMind_AI_Database_Design.md`, `db/schema.sql`

## How the three required pillars map to the system

The guidelines grade the project on three pillars that must work together. Each pillar has a clear home in the architecture, and every user action crosses all three.

| Pillar | Home in the system | What it covers |
| --- | --- | --- |
| 1 · Web interface | React single-page app | Deck builder, recommendations with explanations, deck analysis, meta explorer, collection, admin console |
| 2 · Database | PostgreSQL + pgvector | 30 tables in 6 domains, with keys, constraints, lineage, data-quality logging and vector search |
| 3 · Algorithmic | Engine + training pipeline | Embeddings, clustering, learning-to-rank and constrained selection, evaluated against co-occurrence baselines |

## Scope of the first version

The research recommends a narrow, measurable prototype first.

* **Format:** TCG Advanced only. OCG, Master Duel and Genesys have different card pools and limits; the schema already has room for them.
* **Task:** complete the Main Deck of a partial deck: import, card lookup, recommendations, legality filter, short explanation.
* **Later:** card swaps, preference tuning and the heavier models, once data quality and the baseline results are checked.

Success rests on three things: decks we are allowed to use, an independent legality engine, and measurements that beat the simplest recommenders.

## Development roadmap

1. **Baseline and data pipeline:** load cards and approved deck sources, build the deck × card matrix, implement frequency and co-occurrence baselines.
2. **Representation and clustering:** train Item2Vec, cluster decks with UMAP + HDBSCAN, show the meta map.
3. **Advanced model:** a denoising autoencoder in PyTorch that turns a partial deck into completion scores.
4. **Rules and explanations:** run every suggestion through the legality layer; explain it by its cluster or engine.
5. **Evaluation:** hidden-card tests with Recall@K and NDCG@K, plus the share of legal recommendations, against the baselines.

## Architecture diagram

Five lanes, left to right: who uses the system, what serves them, where data lives, what runs in the background, and where data comes from. Numbers 1–6 trace one recommendation request.

![DeckMind AI architecture diagram](images/architecture-diagram.png)

Colour key: orange = user request, green = data ingestion, violet = training & publishing, dashed blue = background jobs, dashed grey = optional.

In the full diagram, solid boxes are our code or our stores; dashed boxes are outside our control. Dashed lines are asynchronous or optional.

Simplified version of the same diagram (renders on GitHub and in most Markdown viewers):

```mermaid
flowchart LR
  subgraph L1["1 · Client"]
    P([Player]) --> SPA[React single-page app]
    AD([Team admin]) --> SPA
    CDN[Static hosting / CDN] --> SPA
  end
  subgraph L2["2 · Backend API (FastAPI)"]
    API[API layer<br/>routers + JWT + validation] --> SVC[Service layer]
    SVC --> ENG[Recommendation engine<br/>cluster-first, 8 steps]
    SVC --> DAL[Data access layer]
    ENG --> DAL
  end
  subgraph L3["3 · Data layer"]
    OBJ[(Object storage)]
    RED[(Redis queue + cache)]
    PG[(PostgreSQL 16 + pgvector<br/>30 tables, 6 domains)]
  end
  subgraph L4["4 · Offline pipelines"]
    ETL[ETL worker<br/>approved sources only]
    ML[ML training & clustering<br/>Item2Vec, DAE, HDBSCAN, ranker]
    MLF[MLflow]
  end
  subgraph L5["5 · External sources (terms-reviewed)"]
    YGO[YGOPRODeck API v7]
    HF[Hugging Face yugioh-decks]
    YCS[Konami YCS decklists]
    ARC[YGOPRODeck tournament archive]
    YGR[YGOResources API]
    BAN[Konami F&L list + rulebook]
  end
  SPA -- "1 · REST + JWT" --> API
  API -- "6 · JSON reply" --> SPA
  SPA -- "card images" --> OBJ
  DAL -- "5 · SQL" --> PG
  API -. "enqueue job" .-> RED
  RED -. "worker pulls job" .-> ETL
  YGO --> ETL
  HF --> ETL
  YCS --> ETL
  ARC --> ETL
  YGR --> ETL
  BAN --> ETL
  ETL -- "images (once)" --> OBJ
  ETL -- "bulk upsert" --> PG
  PG -- "SQL snapshot" --> ML
  ML -- "publish results" --> PG
  ML --> MLF
  OBJ -. "load models" .-> ENG
  ENG -. "optional" .-> LLM[LLM API, optional]
```

## The components

Each lane is a deployable unit or a store. Code that both training and serving need (feature building, encoders) lives in one shared Python package, `deckmind_ml`, so the model sees the same features online as it saw in training.

### Lane 1 · React single-page app

Collects input and presents results. Holds no business rules beyond form validation.

* Six areas: deck builder & import, recommendations, deck analysis, meta explorer, collection & preferences, admin console.
* Talks to the backend through a typed client generated from the backend's OpenAPI schema, so request and response shapes cannot drift.
* TanStack Query caches server data; Zustand holds the deck being edited.
* Card images load from our CDN copy, never from the source site.

### Lane 2 · FastAPI service

The only component users reach. Four internal layers, each calling only the one below it.

* **API layer:** routes, JWT authentication, rate limiting, request validation with Pydantic.
* **Service layer:** business logic per area (decks, legality, recommendations, analysis, meta, collection, feedback, admin).
* **Recommendation engine:** the 8-step inference pipeline, running in the same process with models cached in memory. It works cluster-first (two-stage retrieval): the deck is matched to an archetype cluster, then candidates come from that sub-space, so off-archetype cards are not suggested.
* **Data access layer:** SQLAlchemy repositories, Alembic migrations, and the client that enqueues background jobs.

### Lane 3 · PostgreSQL + pgvector, Redis, object storage

PostgreSQL is the system of record for everything, including the learned vectors.

* **PostgreSQL 16 + pgvector:** relational tables, JSONB for raw payloads, vector columns with HNSW indexes for nearest-neighbour search, views for legality and meta statistics.
* **Redis:** the job queue between the API and the worker, and a short-lived cache.
* **Object storage:** card images (re-hosted), model files and training snapshots.

### Lane 4 · ETL worker and ML pipeline

Everything slow happens here, never inside a web request.

* **ETL worker:** pulls data from approved sources on a schedule, lands raw JSON, validates, normalizes card ids and names, groups near-duplicate decks, marks verified results, loads clean rows, logs runs and data-quality issues.
* **ML pipeline:** builds features, trains embeddings and the ranker, runs the clustering algorithms, evaluates against baselines, registers versions in MLflow and publishes results to the database.
* **MLflow:** tracks every experiment so results in the report are reproducible.

### Lane 5 · Data sources

Only the ETL worker calls them, so their limits and outages never reach users. Each must pass a terms-of-use review first: being visible on a site is not permission to bulk-collect, train on or republish.

* **YGOPRODeck API v7:** main card catalog (sets, archetypes, prices, images, ban status). Allows 20 requests per second; asks clients to store data locally and download images once.
* **Hugging Face yugioh-decks:** initial deck corpus, loaded as community lists.
* **Konami YCS decklists:** official top cuts, the verified competitive sample.
* **YGOPRODeck tournament archive:** event context, decklists and trends.
* **YGOResources API:** rulings and card cross-checks.
* **Konami Forbidden & Limited List and rulebook:** ban lists by format and date; deck-building rules.

### All lanes · Cross-cutting concerns

* Security: Argon2id password hashes, short-lived JWTs, secrets only in environment variables, separate database roles per component.
* Quality: CI on every push (lint, unit tests, API tests, end-to-end tests).
* Reproducibility: Docker Compose starts the whole stack locally with one command; migrations version the schema.
* Observability: structured logs; every recommendation stores its model versions and latency.

## How the components communicate

Three kinds of channels: synchronous HTTPS between the browser and the backend, SQL from our code to PostgreSQL, and an asynchronous job queue for anything slow.

| From → to | Channel | What travels | When |
| --- | --- | --- | --- |
| Browser → CDN | HTTPS GET | App bundle (JS/CSS) and card images | Page load; whenever cards are shown |
| React app → API layer | HTTPS, REST + JSON, `Authorization: Bearer <JWT>` | Deck lists, searches, recommendation requests, feedback; JSON responses | Every user action (synchronous) |
| API → services → engine | In-process Python calls | Pydantic objects: deck, preferences, candidates, scored items | Inside the same request |
| Backend → PostgreSQL | SQL over TCP (SQLAlchemy + psycopg 3 pool) | Reads cards, decks, ban lists, vectors; writes decks, runs, items, feedback | Inside the same request |
| Engine → pgvector | SQL: `ORDER BY embedding <=> :vec LIMIT :k` | Nearest card or deck vectors | Step 3 of each recommendation |
| API → Redis → worker | RQ job queue | Job name and parameters, e.g. `cards_full_sync` | On a schedule or an admin click (asynchronous) |
| Worker → external sources | HTTPS GET, rate-limited, retry with backoff | Card JSON, decklists, ban lists, rulings; only from sources whose terms are approved | Daily version check; weekly decks |
| Worker → PostgreSQL | Bulk `INSERT … ON CONFLICT` / `COPY` | Raw JSON, clean rows, run logs, data-quality issues | After each fetch |
| Worker → object storage | S3 API (PUT) | Card images | Only for images not yet stored |
| ML pipeline ↔ PostgreSQL | SQL | Out: training snapshot. In: embeddings, clusters, pair statistics, model versions | On demand or weekly |
| ML pipeline → MLflow | MLflow tracking API (HTTP); files to object storage | Parameters, metrics, model files | Every training run |
| Object storage → engine | S3 GET | Ranker file, cluster centroids | API start-up and when an admin activates a model |
| Engine → LLM API | HTTPS | Evidence of the top items in; reworded explanations out | Only if the feature flag is on |

## Key flows, step by step

### Get recommendations

*The main demo flow: user action → data operation → analytical output → result*

1. **(1)** The player clicks *Recommend*. The app sends `POST /decks/{id}/recommendations` with mode (complete or improve), number of suggestions, playstyle, budget and "owned cards only".
2. **(2)** The API layer checks the JWT and validates the body, then calls RecommendationService.
3. **(3)** The service loads the deck (including locked cards), the user's preferences, collection and card rules, and the ban list in force. It opens a `recommendation_runs` row and hands everything to the engine.
4. The engine runs its 8 steps: encode the deck as a vector; assign it to an archetype cluster (HDBSCAN `approximate_predict`); gather candidates inside that cluster from the denoising autoencoder, vector search, cluster staples, missing card roles and co-occurrence; drop anything illegal or excluded; score with the ranker; pick the best legal set for the open slots; write an explanation from the evidence.
5. **(4, 5)** The results go through the data access layer into `recommendation_items`, and the run is closed with its latency and model versions.
6. **(6)** The API returns JSON. The app shows each card with its action (add or swap), score and explanation.
7. Accept or reject sends `POST /recommendations/items/{id}/feedback`. Accepting saves a new deck version linked to the old one.

### Import a deck

*Every time a player uploads or pastes a list*

1. The app sends a `.ydk` file or a `ydke://` link to `POST /decks/import`.
2. DeckService splits it into main, extra and side, then resolves each passcode against `cards`, falling back to `card_images` for alternate artworks.
3. Unknown ids are returned to the user as warnings instead of failing the whole import.
4. LegalityService checks section sizes, copies across sections, ban-list limits and extra-deck placement (the `v_deck_legality` view).
5. The deck is stored with its content hash, and the app shows the legality report.

### Refresh the data

*Daily card check, weekly decks*

1. The scheduler enqueues `cards_full_sync`. The worker asks `checkDBVer.php` for the card database version and stops if nothing changed.
2. Otherwise one `cardinfo.php?misc=yes` call returns the full card list. The payload is stored in `raw_payloads`, validated and upserted into the catalog tables. Missing images are downloaded once.
3. The weekly decks job reads only approved sources. It maps names and ids to canonical cards (fuzzy matching for typos), drops exact duplicates by content hash, groups near-duplicates, marks verified results, and attaches the format and the ban list in force on the event date.
4. Problems go to `data_quality_issues`; counts go to `ingestion_runs`.
5. Finally the meta-statistics view and the pair statistics are recomputed.

### Train and publish models

*On demand during development, then weekly*

1. Take a snapshot of the decks, split by date: train on older events, test on newer ones, keeping each near-duplicate group on one side.
2. Build features, train card and deck embeddings and the denoising autoencoder, run the clustering algorithms, train the ranker.
3. Evaluate against the popularity and co-occurrence baselines; log everything to MLflow and add a `model_versions` row that is not yet active.
4. An admin compares metrics in the admin console and activates the new version.
5. The pipeline writes vectors, clusters and assignments to the database; the engine reloads the active models.

## Where the ML goes beyond co-occurrence

The lecturer asked for more than card frequencies and co-occurrence counts, and for clustering as a core tool. Pairwise counts miss higher-order synergies (card C that only works when A and B are both present) and lean towards popular generic cards. In this design, card frequency within the archetype, co-occurrence and Jaccard are kept only as **baselines** and as ranking signals. The engine combines several learned components.

| Component | What it learns | Where it is used |
| --- | --- | --- |
| Item2Vec card embeddings | A vector per card from deck co-membership (word2vec over decks). Captures "plays like" relations even between cards that never appear together. | Step 1 (deck vector), step 3 (vector search) |
| Card-text embeddings | A vector per card from its effect text (sentence-transformers). | New cards with no tournament history; finding functional substitutes |
| Denoising autoencoder (DAE) | Takes a binary deck vector with some cards masked out and learns to rebuild the full deck. Learns global, non-linear patterns, including cards that only work together with two or more others. | Step 3: completion scores for a partial deck (main advanced model) |
| LightGCN (stretch) | Graph convolution on the deck–card bipartite graph; strong on sparse data and multi-card synergies, but much heavier to build. | Alternative candidate source, only if data volume and time allow |
| Learning-to-rank | LightGBM LambdaRank, trained on decks with cards hidden, learns how to weigh all signals. | Step 5 |
| Constrained selection | Chooses the best set, not just the top-k list: deck size, copies, locked cards, budget, role balance (OR-Tools CP-SAT). | Step 6 |
| Explanations | SHAP values from the ranker plus the evidence that produced each candidate. | Step 7 and the UI |

### Clustering inside the system

| What is clustered | Algorithms compared | What the clusters do in the product |
| --- | --- | --- |
| Decks → archetypes and sub-variants | UMAP + HDBSCAN (handles noise, no fixed k) vs K-Means, agglomerative (Jaccard) and Gaussian mixtures; judged by silhouette, Davies–Bouldin, and ARI/NMI against source labels | Two-stage retrieval: step 2 assigns the deck to a cluster and step 3 searches inside it. Also "staples of your archetype" candidates, meta-explorer map, evaluation per archetype. Works without manual archetype names, which lag behind the meta and miss hybrid decks |
| Cards → functional roles | K-Means or HDBSCAN on text embeddings + play statistics, then named by the team (hand traps, starters, extenders, removal…). These names are heuristics, never hard rules | "Your deck lacks a role" candidates, role mix in deck analysis, explanations |
| Card graph → engines | Louvain / Leiden community detection on the NPMI-weighted card graph, or K-Means on card embeddings | Engines of a few cards (typically 3–5) that work as one unit: suggest the whole package instead of a card that is useless alone; card network view |
| Decks over time | Same deck clustering per ban-list period | Meta trends: which archetypes rise or fall after a list change |

Evaluation: hide some cards from held-out decks and measure whether the system recovers them (Recall@K, NDCG@K, MRR) and how many recommendations are legal, always beside the frequency and co-occurrence baselines. The split is by date, and near-identical decks stay on the same side. Co-occurrence shows a pattern in the data, not proven synergy or a higher win rate. A short user test with players adds acceptance rate and usability.

## Game rules the system enforces

These are hard constraints, checked by LegalityService and the `v_deck_legality` view against the format and the ban list in force on the date. A partial deck is valid input as long as it breaks none of them.

| Part | Rule |
| --- | --- |
| Main Deck | 40–60 cards in a finished deck; a partial deck may have fewer |
| Extra Deck | Up to 15 cards, only Fusion, Synchro, Xyz and Link monsters |
| Side Deck | Up to 15 cards, kept separate from Main and Extra |
| Copies | Up to 3 of a card across all three sections, subject to the ban list |
| Forbidden / Limited / Semi-Limited | 0 / 1 / 2 copies, by the list in force for that date and format |

Strategic roles such as starter, extender or hand trap are not rules. They are play concepts that cannot be read reliably from catalog data, so the system treats them as heuristic labels and soft signals only.

## Similar systems and research

Existing Yu-Gi-Oh! tools offer deck builders, catalogs and statistics; none of them publicly runs a learned model over the whole deck. DeckMind AI's edge is not having a deck builder but recommendations that depend on the entire deck, keep the cards the user locks, check legality and show the data behind each suggestion.

| System | What it offers | Where DeckMind AI differs |
| --- | --- | --- |
| [Yu-Gi-Oh! NEURON](https://www.yugioh-card.com/en/products/neuron/) (Konami) | Card catalog, deck building, managing competitive activity | Completes a partial deck from historical data |
| [YGOPRODeck](https://ygoprodeck.com/tournaments/) | Deck builder, catalog, deck archive; "top cards used with" from direct counts filtered by declared archetype | Recommendations tailored to the specific deck, with explanations |
| [YGOlytics](https://ygolytics.com/) | Deck building and statistical analysis tools; count-based | Ranks additions and swaps under constraints |
| [YGO.info](https://ygo.info/) | Deck builder that suggests cards | Measured quality and transparent recommendations |

| Research area | Approach | What it means for DeckMind AI |
| --- | --- | --- |
| Hearthstone deck recommendation (IEEE CoG, FDG) | Compared matrix factorization, association rules and autoencoders for rebuilding decks | The team's review reports that DAEs and neural collaborative filtering beat simple frequencies at capturing multi-card dependencies; this supports the DAE as the main model |
| Magic: The Gathering (EDHREC, MTG2Vec) | Moved from raw frequencies to FP-Growth association rules and Item2Vec card vectors | Card vectors support recommendations without manual tags; supports Item2Vec |
| Item2Vec, LightGCN, HDBSCAN papers | Item embeddings for collaborative filtering; graph convolution for recommendation; density-based clustering | The building blocks of steps 1–3 and the deck clustering |

## First draft of the API surface

This is the contract between the frontend and backend teams. FastAPI generates the full schema at `/docs` once the routes exist.

| Endpoint | Purpose | Main tables |
| --- | --- | --- |
| `POST /auth/register · /auth/login · /auth/refresh` | Accounts and tokens | users |
| `GET /cards?query=&type=&archetype=` | Search and autocomplete | cards, card\_images |
| `GET /cards/{card_id}` | Card detail, printings, prices, ban status | cards, card\_printings, card\_prices, banlist\_entries |
| `POST /decks/import` | Parse `.ydk` / `ydke://`, return deck + warnings | decks, deck\_cards |
| `GET · POST · PUT · DELETE /decks/{id}`, `GET /me/decks` | Deck CRUD | decks, deck\_cards |
| `GET /decks/{id}/legality` | Legality report | v\_deck\_legality |
| `GET /decks/{id}/analysis` | Archetype cluster, role mix, statistics | deck\_cluster\_assignments, card\_cluster\_assignments |
| `POST /decks/{id}/recommendations` | Run the engine, return ranked items | recommendation\_runs, recommendation\_items |
| `GET /recommendations/{run_id}` | Reopen a past result | recommendation\_runs, recommendation\_items |
| `POST /recommendations/items/{id}/feedback` | Accept, reject, save for later | recommendation\_feedback |
| `GET /meta/clusters · /meta/clusters/{id} · /meta/cards/{id}/trend` | Meta explorer | clusters, deck\_cluster\_assignments, mv\_card\_meta\_stats |
| `GET · PUT /me/preferences · /me/collection · /me/card-rules` | Personal settings | user\_preferences, user\_collection, user\_card\_rules |
| `POST /admin/jobs/{name}`, `GET /admin/ingestion-runs · /admin/data-quality · /admin/models`, `POST /admin/models/{id}/activate` | Operations (admin role only) | ingestion\_runs, data\_quality\_issues, model\_versions |

## Repository layout

One repository for the whole team, one folder per component (as actually
implemented from 7–13 Dec; this is no longer just a plan — see each
folder's own README):

```
DeckMind-AI/
├─ backend/   FastAPI app: app/{routes,schemas,services}, config.py, database.py
├─ web/       React + Vite: src/{components,pages,services}
├─ ml/        engine/ (recommender.py is the stable import point backend
│             calls; baseline.py today, Reut's trained model later) ·
│             training, evaluation, clustering, preprocessing, notebooks,
│             models, results, tests still to be filled in
├─ etl/       loaders/ (today) · collectors, validation, transformations,
│             tests still to be split out
├─ db/        schema.sql · migrations, queries, seeds
├─ data/      raw, processed, samples, exports (gitignored, not yet used)
├─ docs/      architecture · database · research · data_quality ·
│             project_management · reports · presentations · guidelines
└─ .github/workflows/ci.yml
```

## Environments

**Local:** `docker compose up` starts PostgreSQL with pgvector, Redis, the API, the worker, MLflow and the frontend dev server.

**Hosted demo:** the same containers on student-friendly hosting. Candidates are Vercel for the frontend, Render or Railway for the API and worker, and Supabase or Neon for PostgreSQL (both offer pgvector). `DeckMind_AI_Technology_Stack.md` compares them.

**Secrets** (database URL, JWT key, storage keys) live in environment variables, never in the repository.

## Design decisions and main risks

| Decision | Why | Alternative considered |
| --- | --- | --- |
| One backend that also hosts inference | One service to deploy and debug for a small team; the engine is a separate package, so it can be split out later | A separate ML microservice |
| Heavy work offline, light work per request | Embeddings, clusters and pair statistics are precomputed; a request only does lookups, scoring and selection | Computing everything on demand |
| One relational database with pgvector | Vectors join directly with card data, ban lists and user rules in one query; one system to secure and back up | MongoDB, a separate vector database, or a graph database |
| Job queue for anything slow | Imports and training never block a web request or time out | Running jobs inside API requests |
| Keep raw payloads | Cleaning can be re-run without calling the source again; every row traces back to its import | Transform in memory and discard |

| Risk | Effect | Mitigation in the design |
| --- | --- | --- |
| Too few usable decklists, or terms that forbid training | Weak training data; no DAE | Six candidate sources, each gated by a terms review (`data_sources.terms_status`); verified results kept apart from community lists; start from baselines that need less data |
| Card identity mismatches | Wrong or lost cards in decks | Alternate-art ids resolved through `card_images`; fuzzy name matching; "???" placeholder cards flagged; issues logged |
| Meta drift and data leakage | Inflated offline scores | Ban list stored on every deck; time-based train/test split; near-identical decks grouped on one side |
| New cards with no history | Never recommended | Card-text embeddings as a cold-start signal |
| Slow responses | Poor demo | Precomputed vectors with HNSW indexes; cache by deck content hash |
| Advanced models overfit or take too long | Late or weak ML pillar | DAE only after baselines exist; LightGCN kept as a stretch goal |
| No real users for evaluation | Hard to prove value | Hidden-card evaluation on held-out decks plus a small user test |

## Open questions for the meeting

1. Which of the six sources pass the terms review, and how many usable decks do they give? This decides whether the DAE and LightGCN are realistic.
2. May we train on the Hugging Face deck corpus, or only use it for exploration and evaluation?
3. Do users need an account to get recommendations, or is a guest mode acceptable?
4. Is the optional LLM rewording of explanations worth its evaluation cost under the guidelines, or should explanations stay template-based?
5. Is free-tier hosting acceptable for the final demo?

## Sources

- [YGOPRODeck API guide](https://app.ygoprodeck.com/api-guide/)
- [Hugging Face yugioh-decks](https://huggingface.co/datasets/feregrino/yugioh-decks)
- [Konami YCS Houston top 32](https://yugiohblog.konami.com/2026/ycs/ycs-houston-advanced-main-event-top-32-deck-lists/)
- [YGOPRODeck tournament archive](https://ygoprodeck.com/tournaments/)
- [YGOResources API](https://db.ygoresources.com/about/api)
- [YDK format notes](https://github.com/jacksonrayhamilton/ydk-mode)
- [Official rulebook](https://img.yugioh-card.com/ygo_cms/ygo/all/uploads/Rulebook_v9_en.pdf)
- [Forbidden & Limited List](https://www.yugioh-card.com/en/limited/)
- Barkan & Koenigstein 2016, [Item2Vec](https://doi.org/10.1109/MLSP.2016.7738886)
- Bhatt et al. 2018, [Hearthstone deckbuilding](https://doi.org/10.1145/3235765.3235792)
- Campello et al. 2013, [HDBSCAN](https://doi.org/10.1007/978-3-642-37456-2_14)
- Chen & Gao 2020, [Hearthstone deck recommendation](https://doi.org/10.1109/CoG47356.2020.9231649)
- He et al. 2020, [LightGCN](https://doi.org/10.1145/3397271.3401063)
- McInnes et al. 2017, [hdbscan](https://doi.org/10.21105/joss.00205)
- Zhang & Nealen 2019, [evaluating deck recommendations](https://doi.org/10.1109/TG.2019.2936746)
- Final\_Project\_Guidelines\_2026
- DeckMind AI proposal, lecturer feedback and the team's research files.
