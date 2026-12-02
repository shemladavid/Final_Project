# DeckMind AI Database Design

Oct 31, 2026 · @זיו קורולקר

DeckMind AI uses one **relational** database: PostgreSQL 16 or newer with the pgvector extension. The schema has 30 tables in 6 domains, linked by foreign keys, plus 2 views and 1 materialized view. It was loaded into a local PostgreSQL 16 instance with sample rows to check that every key, constraint and view works; the full DDL script is in `DeckMind_schema.sql`.

**Updated 4 Nov 2026 with the team's research.** From the data and market research: the first version targets the TCG Advanced format; every data source must pass a terms-of-use review before it is loaded; verified tournament results are kept apart from general community decklists; near-identical decks are grouped so they cannot leak across the train/test split; and partial decks are valid input. From the ML research: a denoising-autoencoder model type for deck completion. The six planned data sources are seeded in `data_sources` (domain F).

## Database type and conventions

**Relational, not document-based.** The data is built from many-to-many relations with rules on them: a deck holds cards with quantities and sections, a card sits on ban lists that change by date, a user owns cards and sets rules on them. Foreign keys and CHECK constraints keep these consistent inside the database. JSONB covers the few semi-structured parts, and pgvector stores learned vectors beside the card data so one query can search vectors and filter by ban status. The comparison with MongoDB, Neo4j and vector databases is in `DeckMind_AI_Technology_Stack.md`.

Conventions used in every table:

- **Names:** `snake_case`, plural table names, `<entity>_id` for keys.
- **Primary keys:** `GENERATED ALWAYS AS IDENTITY` integers; UUIDs where an id appears in URLs (`users`, `recommendation_runs`); natural keys only where the world already has one (`cards.card_id` is the 8-digit passcode used in `.ydk` files).
- **Junction tables** (deck\_cards, banlist\_entries, card\_printings, user\_collection, user\_card\_rules) use composite primary keys or a unique constraint on the pair.
- **Closed value sets** are PostgreSQL `ENUM` types (listed near the end).
- **Times** are `timestamptz`; calendar facts (release, event, ban-list dates) are `date`.
- **Money** is `numeric(10,2)` plus an ISO currency code.
- **Flexible data** (raw payloads, hyperparameters, explanation evidence) is `jsonb`.
- **Vectors** are pgvector `vector(n)` with HNSW indexes for cosine distance.
- **Lineage:** imported rows carry `ingestion_run_id`, pointing at the job that wrote them.

## Domains at a glance

![Schema domains and load order](images/database-domains.png)

```mermaid
flowchart BT
  F["1 · F Ingestion & data quality · 4 tables"]
  A["2 · A Card catalog · 8 tables · the hub"]
  C["3 · C Users · 4 tables"]
  B["4 · B Tournaments & decks · 3 tables"]
  E["5 · E ML & analytics · 8 tables"]
  D["6 · D Recommendations · 3 tables"]
  A -- lineage --> F
  C -- cards --> A
  B -- "cards, ban lists" --> A
  B -- owner --> C
  B -- "source, lineage" --> F
  E -- "card vectors, pairs" --> A
  E -- "deck vectors, clusters" --> B
  D --> A
  D --> B
  D --> C
  D -- "models, clusters" --> E
```

Arrows point from a domain to the domain it references; numbers give the migration and seed-data load order.

The card catalog is the hub that every other domain points at. Because no reference points downward, migrations and seed data can run in this order without deferred constraints.

## Relationships

The schema has 56 foreign keys. Cardinality reads parent : child: **1 : N** means every child row must have a parent; **0..1 : N** means the foreign key is optional; **1 : 1** means the child's primary key is also its foreign key. The many-to-many relations are resolved by junction tables: decks ⇄ cards (`deck_cards`), ban lists ⇄ cards (`banlist_entries`), sets ⇄ cards (`card_printings`), users ⇄ cards (`user_collection`, `user_card_rules`).

| Parent (one) | Child (many) | Foreign key | Cardinality | Domain |
| --- | --- | --- | --- | --- |
| archetypes | cards | `archetype_id` | 0..1 : N | A → A |
| ingestion\_runs | cards | `last_ingestion_run_id` | 0..1 : N | F → A |
| cards | card\_images | `card_id` | 1 : N | A → A |
| cards | card\_printings | `card_id` | 1 : N | A → A |
| card\_sets | card\_printings | `set_id` | 1 : N | A → A |
| cards | card\_prices | `card_id` | 1 : N | A → A |
| banlists | banlist\_entries | `banlist_id` | 1 : N | A → A |
| cards | banlist\_entries | `card_id` | 1 : N | A → A |
| data\_sources | tournaments | `source_id` | 1 : N | F → B |
| banlists | tournaments | `banlist_id` | 0..1 : N | A → B |
| ingestion\_runs | tournaments | `ingestion_run_id` | 0..1 : N | F → B |
| users | decks | `owner_user_id` | 0..1 : N | C → B |
| data\_sources | decks | `source_id` | 0..1 : N | F → B |
| tournaments | decks | `tournament_id` | 0..1 : N | B → B |
| decks | decks | `parent_deck_id` | 0..1 : N | B → B (self) |
| banlists | decks | `banlist_id` | 0..1 : N | A → B |
| ingestion\_runs | decks | `ingestion_run_id` | 0..1 : N | F → B |
| decks | deck\_cards | `deck_id` | 1 : N | B → B |
| cards | deck\_cards | `card_id` | 1 : N | A → B |
| users | user\_preferences | `user_id` | 1 : 1 | C → C |
| users | user\_collection | `user_id` | 1 : N | C → C |
| cards | user\_collection | `card_id` | 1 : N | A → C |
| users | user\_card\_rules | `user_id` | 1 : N | C → C |
| cards | user\_card\_rules | `card_id` | 1 : N | A → C |
| decks | recommendation\_runs | `deck_id` | 1 : N | B → D |
| users | recommendation\_runs | `user_id` | 0..1 : N | C → D |
| banlists | recommendation\_runs | `banlist_id` | 0..1 : N | A → D |
| model\_versions | recommendation\_runs | `embedding_model_id` | 0..1 : N | E → D |
| model\_versions | recommendation\_runs | `ranker_model_id` | 0..1 : N | E → D |
| model\_versions | recommendation\_runs | `clustering_model_id` | 0..1 : N | E → D |
| clusters | recommendation\_runs | `detected_cluster_id` | 0..1 : N | E → D |
| recommendation\_runs | recommendation\_items | `run_id` | 1 : N | D → D |
| cards | recommendation\_items | `card_id` | 1 : N | A → D |
| cards | recommendation\_items | `replaces_card_id` | 0..1 : N | A → D |
| recommendation\_items | recommendation\_feedback | `item_id` | 1 : N | D → D |
| users | recommendation\_feedback | `user_id` | 1 : N | C → D |
| cards | card\_embeddings | `card_id` | 1 : N | A → E |
| model\_versions | card\_embeddings | `model_id` | 1 : N | E → E |
| cards | card\_text\_embeddings | `card_id` | 1 : N | A → E |
| model\_versions | card\_text\_embeddings | `model_id` | 1 : N | E → E |
| decks | deck\_embeddings | `deck_id` | 1 : N | B → E |
| model\_versions | deck\_embeddings | `model_id` | 1 : N | E → E |
| model\_versions | clusters | `model_id` | 1 : N | E → E |
| decks | deck\_cluster\_assignments | `deck_id` | 1 : N | B → E |
| model\_versions | deck\_cluster\_assignments | `model_id` | 1 : N | E → E |
| clusters | deck\_cluster\_assignments | `cluster_id` | 0..1 : N | E → E |
| cards | card\_cluster\_assignments | `card_id` | 1 : N | A → E |
| model\_versions | card\_cluster\_assignments | `model_id` | 1 : N | E → E |
| clusters | card\_cluster\_assignments | `cluster_id` | 0..1 : N | E → E |
| model\_versions | card\_pair\_stats | `model_id` | 1 : N | E → E |
| cards | card\_pair\_stats | `card_a_id` | 1 : N | A → E |
| cards | card\_pair\_stats | `card_b_id` | 1 : N | A → E |
| data\_sources | ingestion\_runs | `source_id` | 1 : N | F → F |
| ingestion\_runs | raw\_payloads | `ingestion_run_id` | 1 : N | F → F |
| ingestion\_runs | data\_quality\_issues | `ingestion_run_id` | 1 : N | F → F |
| raw\_payloads | data\_quality\_issues | `raw_id` | 0..1 : N | F → F |

## A · Card catalog

Reference data about every card, filled from the YGOPRODeck API. The ERDs in this doc show key columns only (PK primary key, FK foreign key, UK unique); full fields are in the tables under each diagram.

```mermaid
erDiagram
    cards {
        integer card_id PK
        integer konami_id UK
        text name UK
        integer archetype_id FK
        bigint last_ingestion_run_id FK
    }
    archetypes {
        integer archetype_id PK
        text name UK
    }
    card_images {
        integer image_id PK
        integer card_id FK
    }
    card_sets {
        integer set_id PK
        text set_name UK
    }
    card_printings {
        integer printing_id PK
        integer card_id FK
        integer set_id FK
    }
    card_prices {
        bigint price_id PK
        integer card_id FK
    }
    banlists {
        integer banlist_id PK
    }
    banlist_entries {
        integer banlist_id PK,FK
        integer card_id PK,FK
    }
    archetypes |o--o{ cards : "archetype_id"
    ingestion_runs |o--o{ cards : "last_ingestion_run_id"
    cards ||--o{ card_images : "card_id"
    cards ||--o{ card_printings : "card_id"
    card_sets ||--o{ card_printings : "set_id"
    cards ||--o{ card_prices : "card_id"
    banlists ||--o{ banlist_entries : "banlist_id"
    cards ||--o{ banlist_entries : "card_id"
```

### cards

One row per unique card (canonical passcode). Core reference table for everything else.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `card_id` | integer | PK | Canonical 8-digit passcode = YGOPRODeck "id". Natural key, used in .ydk files. |
| `konami_id` | integer | unique · optional | Konami database id (misc\_info.konami\_id). |
| `name` | text | unique · required | English card name. |
| `kind` | card\_kind | required | monster / spell / trap / skill / token. |
| `frame_type` | frame\_type | required | API frameType: normal, effect, fusion, synchro, xyz, link, \*\_pendulum, spell, trap ... |
| `type_line` | text | required | API "type" text, e.g. "Union Effect Monster", "Spell Card". |
| `race` | text | optional | Monster type (Fiend, Machine ...) or Spell/Trap subtype (Continuous, Quick-Play, Field ...). |
| `attribute` | monster\_attribute | optional | Monsters only: DARK, LIGHT, EARTH, WATER, FIRE, WIND, DIVINE. |
| `level` | smallint | optional · 0–13 | Level or Rank; NULL for Link monsters and non-monsters. |
| `link_rating` | smallint | optional · 1–8 | Link rating (API linkval); Link monsters only. |
| `link_markers` | text\[\] | optional | Arrow directions, e.g. {Top,Bottom-Left}; Link monsters only. |
| `atk` | smallint | optional · ≥ 0 | ATK; NULL when printed as "?" or not a monster. |
| `def` | smallint | optional · ≥ 0 | DEF; NULL for Link monsters, "?" or non-monsters. |
| `pendulum_scale` | smallint | optional · 0–13 | Pendulum scale (API scale). |
| `archetype_id` | integer | FK → archetypes · optional | NULL if the card belongs to no archetype. |
| `description` | text | required | Full effect / flavour text. Input to text embeddings. |
| `is_extra_deck` | boolean | generated | True for Fusion/Synchro/Xyz/Link frames. Used by the legality check. |
| `is_placeholder` | boolean | required · default false | True for the source's "???" placeholder used in unrevealed tournament lists; excluded from training. |
| `tcg_release_date` | date | optional | First TCG release (misc\_info.tcg\_date). Needed for time-correct training data. |
| `ocg_release_date` | date | optional | First OCG release (misc\_info.ocg\_date). |
| `search_tsv` | tsvector | generated | Full-text vector over name + description for card search. |
| `last_ingestion_run_id` | bigint | FK → ingestion\_runs · optional | Last sync that touched this row (lineage). |
| `created_at` | timestamptz | required · default now() | Row creation time. |
| `updated_at` | timestamptz | required · default now() | Last change (errata, new archetype tag ...). |

Row rules: monster-only fields (attribute, level, ATK, DEF, link rating) must be empty for spells and traps; `link_rating` only on Link frames.

### archetypes

Official card families (e.g. "K9", "ABC"), from YGOPRODeck archetypes.php.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `archetype_id` | integer | PK (identity) | Surrogate key. |
| `name` | text | unique · required | Archetype name as published by the source. |
| `created_at` | timestamptz | required · default now() | Row creation time. |

### card\_images

Artworks per card. `image_id` is also the passcode of an alternate artwork, so this table resolves alt-art ids in imported decks.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `image_id` | integer | PK | YGOPRODeck card\_images.id (equals card\_id for the original art). |
| `card_id` | integer | FK → cards · required | The canonical card. |
| `is_primary` | boolean | required · default false | True for the default artwork; at most one per card (partial unique index). |
| `source_url` | text | required | Original image URL; downloaded once, never hotlinked. |
| `storage_key` | text | optional | Path of our copy in object storage (full size). |
| `storage_key_small` | text | optional | Path of the small thumbnail copy. |
| `storage_key_cropped` | text | optional | Path of the cropped-art copy. |
| `downloaded_at` | timestamptz | optional | When our copy was made; NULL = still to download. |

### card\_sets

Products / booster sets (cardsets.php).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `set_id` | integer | PK (identity) | Surrogate key. |
| `set_name` | text | unique · required | Set name, e.g. "Metal Raiders". |
| `set_code` | text | optional | Set prefix, e.g. "MRD". |
| `num_cards` | integer | optional · ≥ 0 | Number of cards in the set. |
| `tcg_release_date` | date | optional | TCG release date. |

### card\_printings

Junction cards ⇄ card\_sets: which card was printed in which set, at which rarity. Unique on (card\_id, set\_id, print\_code, rarity).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `printing_id` | integer | PK (identity) | Surrogate key. |
| `card_id` | integer | FK → cards · required | The card printed. |
| `set_id` | integer | FK → card\_sets · required | The set it appeared in. |
| `print_code` | text | required | Printed code, e.g. "MRD-098". |
| `rarity` | text | required | e.g. "Common", "Starlight Rare". |
| `rarity_code` | text | optional | e.g. "(StR)". |

### card\_prices

Price history per card and vendor (API card\_prices). Feeds the budget extension. Unique on (card\_id, vendor, captured\_on).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `price_id` | bigint | PK (identity) | Surrogate key. |
| `card_id` | integer | FK → cards · required | The card priced. |
| `vendor` | price\_vendor | required | cardmarket, tcgplayer, ebay, amazon, coolstuffinc. |
| `price` | numeric(10,2) | required · ≥ 0 | Lowest listed price; a 0.00 from the API means missing, so no row is stored. |
| `currency` | char(3) | required | ISO 4217 code: EUR for cardmarket, USD for the others. |
| `captured_on` | date | required | Snapshot date. |

### banlists

Forbidden & Limited lists over time. Each list is valid from `effective_date` until the next one of the same format. Unique on (format, effective\_date).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `banlist_id` | integer | PK (identity) | Surrogate key. |
| `format` | game\_format | required | tcg, ocg, goat, master\_duel ... |
| `effective_date` | date | required | First day the list applies. |
| `source_url` | text | optional | Where the list was published. |
| `notes` | text | optional | Free text. |

### banlist\_entries

Junction banlists ⇄ cards. A card not listed is Unlimited (3 copies).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `banlist_id` | integer | PK · FK → banlists | The list. |
| `card_id` | integer | PK · FK → cards | The card. |
| `status` | ban\_status | required | forbidden / limited / semi\_limited. |
| `max_copies` | smallint | generated | 0, 1 or 2 from status. Read directly by the legality check. |

## B · Tournaments & decks

All decks live in one table whatever their origin, so the ML code and the app read decks the same way. `deck_cards` is the main training table.

```mermaid
erDiagram
    tournaments {
        bigint tournament_id PK
        smallint source_id FK
        integer banlist_id FK
        bigint ingestion_run_id FK
    }
    decks {
        bigint deck_id PK
        uuid owner_user_id FK
        smallint source_id FK
        bigint tournament_id FK
        bigint parent_deck_id FK
        integer banlist_id FK
        bigint ingestion_run_id FK
    }
    deck_cards {
        bigint deck_id PK,FK
        integer card_id PK,FK
        deck_section section PK
    }
    data_sources ||--o{ tournaments : "source_id"
    banlists |o--o{ tournaments : "banlist_id"
    ingestion_runs |o--o{ tournaments : "ingestion_run_id"
    users |o--o{ decks : "owner_user_id"
    data_sources |o--o{ decks : "source_id"
    tournaments |o--o{ decks : "tournament_id"
    decks |o--o{ decks : "parent_deck_id"
    banlists |o--o{ decks : "banlist_id"
    ingestion_runs |o--o{ decks : "ingestion_run_id"
    decks ||--o{ deck_cards : "deck_id"
    cards ||--o{ deck_cards : "card_id"
```

### tournaments

Competitive events whose top decks form the training data. Unique on (source\_id, external\_id).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `tournament_id` | bigint | PK (identity) | Surrogate key. |
| `source_id` | smallint | FK → data\_sources · required | Where the event was imported from. |
| `external_id` | text | required | Event id at the source. |
| `name` | text | required | Event name. |
| `tier` | event\_tier | required · default 'other' | world\_championship, wcq\_national, ycs, regional, locals, online ... Used to weight decks. |
| `format` | game\_format | required · default 'tcg' | Game format played. |
| `banlist_id` | integer | FK → banlists · optional | The list in force on start\_date. |
| `country_code` | char(2) | optional | ISO 3166-1 alpha-2 country. |
| `start_date` | date | required | First day of the event. |
| `end_date` | date | optional · ≥ start\_date | Last day of the event. |
| `player_count` | integer | optional · > 0 | Attendance, when published. |
| `url` | text | optional | Coverage page. |
| `ingestion_run_id` | bigint | FK → ingestion\_runs · optional | Lineage. |

### decks

Every deck, whatever its origin: tournament lists (training data), user decks, and generated improved versions. Unique on (source\_id, external\_id); imported decks are also unique on (content\_hash, tournament\_id) to block duplicates.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `deck_id` | bigint | PK (identity) | Surrogate key. |
| `origin` | deck\_origin | required | tournament (verified or archive event lists), community (general lists, e.g. the Hugging Face corpus), user, generated. |
| `owner_user_id` | uuid | FK → users · optional | Required when origin = user (CHECK). |
| `source_id` | smallint | FK → data\_sources · optional | Required for tournament and community decks (CHECK). |
| `external_id` | text | optional | Deck id at the source. |
| `tournament_id` | bigint | FK → tournaments · optional | NULL for user decks. |
| `parent_deck_id` | bigint | FK → decks · optional | Self-reference: the deck this version was derived from (accepted recommendations). |
| `name` | text | required | Deck title. |
| `source_archetype_label` | text | optional | Archetype as labelled by the source (noisy); compared with our clusters (ARI/NMI). |
| `placement` | text | optional | Result text, e.g. "Top 8". |
| `placement_rank` | smallint | optional · ≥ 1 | Numeric best rank (1, 2, 4, 8 ...) used as a sample weight. |
| `format` | game\_format | required · default 'tcg' | Format the deck is built for; the first version uses TCG Advanced only. |
| `banlist_id` | integer | FK → banlists · optional | List the deck is checked against. |
| `event_date` | date | optional | Date played; drives the time-based train/test split. |
| `is_public` | boolean | required · default false | User decks: visible to others or private. |
| `results_verified` | boolean | required · default false · only when origin = tournament | True only when the placement comes from an official or verified event result (e.g. Konami YCS coverage). Separates the verified competitive sample from general lists. |
| `content_hash` | char(64) | required | SHA-256 of the sorted (section, card\_id, qty) list; detects exact duplicates. |
| `near_duplicate_group` | bigint | optional · indexed | Near-identical lists share one group id (set by the ETL); the train/test split keeps each group on one side. |
| `ingestion_run_id` | bigint | FK → ingestion\_runs · optional | Lineage; NULL for user decks. |
| `created_at` | timestamptz | required · default now() | Row creation time. |
| `updated_at` | timestamptz | required · default now() | Last edit. |

### deck\_cards

Junction decks ⇄ cards: the content of every deck.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `deck_id` | bigint | PK · FK → decks | The deck (rows are deleted with it). |
| `card_id` | integer | PK · FK → cards | Canonical card id; alt-art ids are resolved on import. |
| `section` | deck\_section | PK | main, extra or side. |
| `quantity` | smallint | required · 1–3 | Copies in this section. Totals across sections are checked by v\_deck\_legality. |
| `is_locked` | boolean | required · default false | User decks: the player wants to keep this card; never proposed for a swap. |

## C · Users

Accounts and personal settings. Deleting a user cascades to their preferences, collection, rules, decks and feedback.

```mermaid
erDiagram
    users {
        uuid user_id PK
    }
    user_preferences {
        uuid user_id PK,FK
    }
    user_collection {
        uuid user_id PK,FK
        integer card_id PK,FK
    }
    user_card_rules {
        uuid user_id PK,FK
        integer card_id PK,FK
    }
    users ||--o| user_preferences : "user_id"
    users ||--o{ user_collection : "user_id"
    cards ||--o{ user_collection : "card_id"
    users ||--o{ user_card_rules : "user_id"
    cards ||--o{ user_card_rules : "card_id"
```

### users

Registered accounts. The only personal data kept is email and display name.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `user_id` | uuid | PK · default gen\_random\_uuid() | Not guessable in URLs. |
| `email` | text | required · must contain @ · unique on lower(email) | Login; unique regardless of letter case. |
| `password_hash` | text | required | Argon2id hash. Plain passwords are never stored or logged. |
| `display_name` | text | required | Public nickname. |
| `role` | user\_role | required · default 'player' | player or admin (admin console, ingestion, model activation). |
| `is_active` | boolean | required · default true | Soft-disable an account. |
| `created_at` | timestamptz | required · default now() | Registration time. |
| `last_login_at` | timestamptz | optional | Last successful login. |

### user\_preferences

1 : 1 with users. Defaults applied to every recommendation request.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `user_id` | uuid | PK · FK → users | The account these settings belong to. |
| `preferred_format` | game\_format | required · default 'tcg' | Default format for legality checks. |
| `playstyle` | playstyle | required · default 'any' | any, combo, control, midrange, stun, beatdown, burn. |
| `budget_limit` | numeric(10,2) | optional · ≥ 0 | Max spend on recommended cards; NULL = no limit. |
| `budget_currency` | char(3) | required · default 'USD' | ISO 4217 currency of budget\_limit. |
| `owned_cards_only` | boolean | required · default false | True = only recommend cards in user\_collection. |
| `extra` | jsonb | required · default '{}' | Room for later options (going first/second bias, language ...). |
| `updated_at` | timestamptz | required · default now() | Last change. |

### user\_collection

Junction users ⇄ cards: the cards a player owns.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `user_id` | uuid | PK · FK → users | Owner. |
| `card_id` | integer | PK · FK → cards | Card owned. |
| `quantity` | smallint | required · 1–99 | Copies owned. |
| `added_at` | timestamptz | required · default now() | When it was added. |

### user\_card\_rules

Junction users ⇄ cards: personal never/prefer rules, used as filters (step 4) and ranking features (step 5).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `user_id` | uuid | PK · FK → users | Who set the rule. |
| `card_id` | integer | PK · FK → cards | Card the rule is about. |
| `rule` | card\_rule | required | never\_recommend or prefer. |
| `created_at` | timestamptz | required · default now() | When the rule was set. |

## D · Recommendations

Every click on *Recommend* is stored with its inputs and the exact model versions used, so any result shown in the demo can be reproduced and evaluated.

```mermaid
erDiagram
    recommendation_runs {
        uuid run_id PK
        bigint deck_id FK
        uuid user_id FK
        integer banlist_id FK
        integer embedding_model_id FK
        integer ranker_model_id FK
        integer clustering_model_id FK
        integer detected_cluster_id FK
    }
    recommendation_items {
        bigint item_id PK
        uuid run_id FK
        integer card_id FK
        integer replaces_card_id FK
    }
    recommendation_feedback {
        bigint feedback_id PK
        bigint item_id FK
        uuid user_id FK
    }
    decks ||--o{ recommendation_runs : "deck_id"
    users |o--o{ recommendation_runs : "user_id"
    banlists |o--o{ recommendation_runs : "banlist_id"
    model_versions |o--o{ recommendation_runs : "embedding_model_id"
    model_versions |o--o{ recommendation_runs : "ranker_model_id"
    model_versions |o--o{ recommendation_runs : "clustering_model_id"
    clusters |o--o{ recommendation_runs : "detected_cluster_id"
    recommendation_runs ||--o{ recommendation_items : "run_id"
    cards ||--o{ recommendation_items : "card_id"
    cards |o--o{ recommendation_items : "replaces_card_id"
    recommendation_items ||--o{ recommendation_feedback : "item_id"
    users ||--o{ recommendation_feedback : "user_id"
```

### recommendation\_runs

One row per request: inputs, model versions used and outcome.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `run_id` | uuid | PK · default gen\_random\_uuid() | Run key, also used in the result URL. |
| `deck_id` | bigint | FK → decks · required | The deck analysed. |
| `user_id` | uuid | FK → users · optional | NULL for a guest. |
| `mode` | rec\_mode | required | complete (fill empty slots) or improve (suggest swaps). |
| `status` | run\_status | required · default 'queued' | queued / running / succeeded / failed. |
| `request_params` | jsonb | required · default '{}' | Snapshot of the request, e.g. {"k":10,"playstyle":"combo","budget":40,"owned\_only":false}. |
| `banlist_id` | integer | FK → banlists · optional | List applied by the legality filter. |
| `embedding_model_id` | integer | FK → model\_versions · optional | Card embedding version used. |
| `ranker_model_id` | integer | FK → model\_versions · optional | Ranker version used. |
| `clustering_model_id` | integer | FK → model\_versions · optional | Deck clustering version used. |
| `detected_cluster_id` | integer | FK → clusters · optional | Archetype cluster the deck was matched to. |
| `latency_ms` | integer | optional · ≥ 0 | End-to-end compute time. |
| `error_message` | text | optional | Failure reason. |
| `created_at` | timestamptz | required · default now() | Request time. |

### recommendation\_items

The ranked suggestions of a run, each with its explanation and the evidence behind it. Unique on (run\_id, rank).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `item_id` | bigint | PK (identity) | Surrogate key. |
| `run_id` | uuid | FK → recommendation\_runs · required | The run (items are deleted with it). |
| `rank` | smallint | required · ≥ 1 | Position in the list (1 = best). |
| `action` | rec\_action | required | add (fill a slot) or swap (replace a card). |
| `card_id` | integer | FK → cards · required | Card to add or swap in. |
| `replaces_card_id` | integer | FK → cards · optional | Card to take out; required exactly when action = swap (CHECK). |
| `section` | deck\_section | required | main, extra or side. |
| `quantity` | smallint | required · default 1 · 1–3 | Copies suggested. |
| `score` | real | required | Ranker score. |
| `candidate_sources` | text\[\] | required · default '{}' | Which generators proposed it: {embedding\_ann, cluster\_staple, role\_gap, cooccurrence}. |
| `explanation` | text | required | Sentence shown to the user. |
| `evidence` | jsonb | required · default '{}' | Numbers behind the sentence: cluster inclusion rate, top NPMI partner, role, SHAP values. |

### recommendation\_feedback

Accept / reject clicks: the online evaluation signal and future training labels. Unique on (item\_id, user\_id).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `feedback_id` | bigint | PK (identity) | Surrogate key. |
| `item_id` | bigint | FK → recommendation\_items · required | The suggestion judged. |
| `user_id` | uuid | FK → users · required | Who judged it. |
| `verdict` | feedback\_verdict | required | accepted, rejected, saved\_for\_later. |
| `comment` | text | optional | Optional reason typed by the user. |
| `created_at` | timestamptz | required · default now() | Click time. |

## E · ML & analytics

What the training pipeline publishes back into the database. Every row hangs off a `model_versions` row, so several algorithms (for example HDBSCAN vs K-Means deck clusterings) can sit side by side and be compared, while exactly one version per model type is active.

```mermaid
erDiagram
    model_versions {
        integer model_id PK
    }
    card_embeddings {
        integer card_id PK,FK
        integer model_id PK,FK
    }
    card_text_embeddings {
        integer card_id PK,FK
        integer model_id PK,FK
    }
    deck_embeddings {
        bigint deck_id PK,FK
        integer model_id PK,FK
    }
    clusters {
        integer cluster_id PK
        integer model_id FK
    }
    deck_cluster_assignments {
        bigint deck_id PK,FK
        integer model_id PK,FK
        integer cluster_id FK
    }
    card_cluster_assignments {
        integer card_id PK,FK
        integer model_id PK,FK
        integer cluster_id FK
    }
    card_pair_stats {
        integer model_id PK,FK
        integer card_a_id PK,FK
        integer card_b_id PK,FK
    }
    cards ||--o{ card_embeddings : "card_id"
    model_versions ||--o{ card_embeddings : "model_id"
    cards ||--o{ card_text_embeddings : "card_id"
    model_versions ||--o{ card_text_embeddings : "model_id"
    decks ||--o{ deck_embeddings : "deck_id"
    model_versions ||--o{ deck_embeddings : "model_id"
    model_versions ||--o{ clusters : "model_id"
    decks ||--o{ deck_cluster_assignments : "deck_id"
    model_versions ||--o{ deck_cluster_assignments : "model_id"
    clusters |o--o{ deck_cluster_assignments : "cluster_id"
    cards ||--o{ card_cluster_assignments : "card_id"
    model_versions ||--o{ card_cluster_assignments : "model_id"
    clusters |o--o{ card_cluster_assignments : "cluster_id"
    model_versions ||--o{ card_pair_stats : "model_id"
    cards ||--o{ card_pair_stats : "card_a_id"
    cards ||--o{ card_pair_stats : "card_b_id"
```

### model\_versions

Registry of every trained model, clustering run and statistics snapshot; mirrors MLflow. Unique on (model\_type, version); a partial unique index allows only one active row per model\_type.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `model_id` | integer | PK (identity) | Surrogate key. |
| `model_type` | model\_type | required | card\_embedding, text\_embedding, deck\_encoder, ranker, deck\_clustering, card\_clustering, card\_communities, cooccurrence\_stats, deck\_completion (denoising autoencoder). |
| `version` | text | required | Semantic or date version, e.g. "2026.11.0". |
| `algorithm` | text | required | e.g. "word2vec-sgns", "umap+hdbscan", "lightgbm-lambdarank", "leiden". |
| `hyperparams` | jsonb | required · default '{}' | Settings used, e.g. {"dim":128,"min\_cluster\_size":15}. |
| `metrics` | jsonb | required · default '{}' | Offline results, e.g. recall@10, ndcg@10, silhouette. |
| `training_data_cutoff` | date | optional | Latest event\_date included in training. |
| `train_deck_count` | integer | optional · ≥ 0 | Decks used for training. |
| `artifact_uri` | text | optional | Object-storage path of the model file. |
| `mlflow_run_id` | text | optional | Link to the MLflow run. |
| `is_active` | boolean | required · default false | The version the API serves; at most one per model\_type. |
| `trained_at` | timestamptz | optional | Training end time. |
| `created_at` | timestamptz | required · default now() | Row creation time. |

### card\_embeddings

Behavioural card vectors learned from deck co-membership (Item2Vec, or a GNN later). Cards played together sit close.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `card_id` | integer | PK · FK → cards | The card. |
| `model_id` | integer | PK · FK → model\_versions | Version with model\_type = card\_embedding. |
| `embedding` | vector(128) | required · HNSW index | 128-dimension vector, searched by cosine distance. |

### card\_text\_embeddings

Semantic vectors of card effect text (sentence-transformers). Cover new cards with no deck history (cold start).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `card_id` | integer | PK · FK → cards | The card. |
| `model_id` | integer | PK · FK → model\_versions | Version with model\_type = text\_embedding. |
| `embedding` | vector(384) | required · HNSW index | 384 dimensions, the output size of all-MiniLM-L6-v2. |

### deck\_embeddings

One vector per deck (pooled card vectors or a set encoder). Input to deck clustering and similar-deck search.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `deck_id` | bigint | PK · FK → decks | The deck. |
| `model_id` | integer | PK · FK → model\_versions | Version with model\_type = deck\_encoder. |
| `embedding` | vector(128) | required · HNSW index | 128-dimension vector. |

### clusters

Groups found by one clustering run: deck archetypes and sub-variants, or card roles and card packages. Unique on (model\_id, label\_index).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `cluster_id` | integer | PK (identity) | Surrogate key. |
| `model_id` | integer | FK → model\_versions · required | The clustering run (algorithm + parameters) that produced it. |
| `target` | cluster\_target | required | deck or card. |
| `label_index` | integer | required · ≥ 0 | Label returned by the algorithm; noise (label -1) gets no row. |
| `name` | text | optional | Human label set by the team, e.g. "hand traps", "K9 variants". Role names are heuristics, never hard rules. |
| `description` | text | optional | What characterises the cluster. |
| `size` | integer | required · ≥ 0 | Number of members. |
| `centroid` | vector(128) | optional | Mean vector; assigns a new deck quickly (engine step 2). |
| `top_features` | jsonb | required · default '{}' | Most typical cards or words with inclusion rates, used in explanations. |

### deck\_cluster\_assignments

Which cluster each deck fell into in each clustering run, plus its 2-D map position.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `deck_id` | bigint | PK · FK → decks | The deck. |
| `model_id` | integer | PK · FK → model\_versions | The deck\_clustering run. |
| `cluster_id` | integer | FK → clusters · optional | NULL = noise / outlier (HDBSCAN). |
| `probability` | real | optional · 0–1 | Membership strength (HDBSCAN / GMM). |
| `map_x` | real | optional | UMAP 2-D x for the meta explorer map. |
| `map_y` | real | optional | UMAP 2-D y. |

### card\_cluster\_assignments

Card role or package membership per clustering or community-detection run.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `card_id` | integer | PK · FK → cards | The card. |
| `model_id` | integer | PK · FK → model\_versions | The card\_clustering or card\_communities run. |
| `cluster_id` | integer | FK → clusters · optional | NULL = unassigned. |
| `probability` | real | optional · 0–1 | Membership strength. |
| `map_x` | real | optional | 2-D x for the card map. |
| `map_y` | real | optional | 2-D y. |

### card\_pair\_stats

Co-occurrence statistics per card pair: the **baseline** model and one ranker feature. Only pairs above a support threshold are stored.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `model_id` | integer | PK · FK → model\_versions | The statistics snapshot (model\_type = cooccurrence\_stats). |
| `card_a_id` | integer | PK · FK → cards · card\_a\_id < card\_b\_id | Always the smaller id, so each pair is stored once. |
| `card_b_id` | integer | PK · FK → cards | The larger id. |
| `decks_together` | integer | required · ≥ 0 | Decks containing both cards. |
| `support` | real | required | decks\_together / all decks in the snapshot. |
| `lift` | real | optional | P(a,b) / (P(a)·P(b)). |
| `npmi` | real | optional · -1–1 | Normalised pointwise mutual information. |
| `jaccard` | real | optional · 0–1 | Decks with both cards / decks with either card. |

## F · Ingestion & data quality

Lineage and data-quality bookkeeping for the ETL worker. These tables answer "where did this row come from, and what went wrong on the way?"

```mermaid
erDiagram
    data_sources {
        smallint source_id PK
        text name UK
    }
    ingestion_runs {
        bigint ingestion_run_id PK
        smallint source_id FK
    }
    raw_payloads {
        bigint raw_id PK
        bigint ingestion_run_id FK
    }
    data_quality_issues {
        bigint issue_id PK
        bigint ingestion_run_id FK
        bigint raw_id FK
    }
    data_sources ||--o{ ingestion_runs : "source_id"
    ingestion_runs ||--o{ raw_payloads : "ingestion_run_id"
    ingestion_runs ||--o{ data_quality_issues : "ingestion_run_id"
    raw_payloads |o--o{ data_quality_issues : "raw_id"
```

### data\_sources

Every external origin of data (API, site, file import), with its terms of use.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `source_id` | smallint | PK (identity) | Surrogate key. |
| `name` | text | unique · required | Human name, e.g. "YGOPRODeck API v7". |
| `kind` | source\_kind | required | api, scrape, file\_import, manual. |
| `base_url` | text | optional | Root URL of the source. |
| `provides` | text\[\] | required · default '{}' | What the source supplies: {cards, decks, tournaments, banlists, rulings}. |
| `terms_status` | source\_terms\_status | required · default 'pending\_review' | Result of the terms-of-use review: pending\_review, approved, restricted, rejected. Being visible on a site is not permission to bulk-collect, train on or republish. |
| `terms_reviewed_on` | date | optional | Date the team last checked the terms. |
| `terms_notes` | text | optional | Rate limits and usage rules we must respect (e.g. 20 requests/s, no image hotlinking), and what the review allowed. |
| `is_active` | boolean | required · default false · only when terms\_status = approved | True = polled by the scheduler. The CHECK makes the terms review a hard gate. |
| `created_at` | timestamptz | required · default now() | Row creation time. |

**Seed rows: the sources found in the data research.** All six start as `pending_review` and inactive. No public API offers a bulk download of all decks, so decks come from a dataset, official coverage, a tournament archive and user `.ydk` uploads.

| name | kind | provides | Role in DeckMind AI | Decks loaded as |
| --- | --- | --- | --- | --- |
| [YGOPRODeck API v7](https://app.ygoprodeck.com/api-guide/) | api | cards, banlists | Main card catalog: ids, types, archetypes, effects, ban status | — |
| [Hugging Face yugioh-decks](https://huggingface.co/datasets/feregrino/yugioh-decks) | file\_import | decks | Initial training corpus, after quality and licence checks | community, not verified |
| [Konami YCS decklists](https://yugiohblog.konami.com/2026/ycs/ycs-houston-advanced-main-event-top-32-deck-lists/) | manual | decks, tournaments | Official top-cut lists: the reliable competitive sample for comparison | tournament, `results_verified` = true |
| [YGOPRODeck tournament archive](https://ygoprodeck.com/tournaments/) | scrape | decks, tournaments | Event details and decklists: competitive context and trends | tournament, verified only where the result is confirmed |
| [YGOResources API](https://db.ygoresources.com/about/api) | api | cards, rulings | Supplementary card data and rulings for cross-checks and special cases | — |
| [Konami Forbidden & Limited List](https://www.yugioh-card.com/en/limited/) | manual | banlists | Official ban list per format and effective date | — |

### ingestion\_runs

One row per ETL job execution: the lineage anchor for every imported row.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `ingestion_run_id` | bigint | PK (identity) | Surrogate key. |
| `source_id` | smallint | FK → data\_sources · required | Source the job read. |
| `job_name` | text | required | cards\_full\_sync, banlist\_import, decks\_weekly, images\_sync ... |
| `status` | run\_status | required · default 'queued' | queued / running / succeeded / failed. |
| `source_version` | text | optional | Version reported by the source (YGOPRODeck checkDBVer.php), so unchanged data is skipped. |
| `started_at` | timestamptz | required · default now() | Job start time. |
| `finished_at` | timestamptz | optional · ≥ started\_at | Job end time; NULL while running. |
| `records_fetched` | integer | required · default 0 · ≥ 0 | Records read from the source. |
| `records_upserted` | integer | required · default 0 · ≥ 0 | Records inserted or updated in normalized tables. |
| `records_rejected` | integer | required · default 0 · ≥ 0 | Records that failed validation (details in data\_quality\_issues). |
| `error_message` | text | optional | Failure reason when status = failed. |

### raw\_payloads

Untouched source JSON (the "landing zone"). Cleaning can be re-run without calling the API again. Unique on (entity\_type, external\_id, checksum).

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `raw_id` | bigint | PK (identity) | Surrogate key. |
| `ingestion_run_id` | bigint | FK → ingestion\_runs · required | The run that fetched it. |
| `entity_type` | text | required · one of: card, card\_set, banlist, tournament, deck | Kind of record. |
| `external_id` | text | required | The record id at the source. |
| `payload` | jsonb | required | Full JSON as received. |
| `checksum` | char(64) | required | SHA-256 of the payload; same checksum = nothing changed. |
| `fetched_at` | timestamptz | required · default now() | Download time. |

### data\_quality\_issues

Problems found during validation and cleaning; reviewed in the admin console.

| Field | Type | Key / rules | Description |
| --- | --- | --- | --- |
| `issue_id` | bigint | PK (identity) | Surrogate key. |
| `ingestion_run_id` | bigint | FK → ingestion\_runs · required | The run that found it. |
| `raw_id` | bigint | FK → raw\_payloads · optional | The offending raw record, if any. |
| `entity_type` | text | required | card, deck, tournament, banlist ... |
| `external_id` | text | optional | Source id of the record with the problem. |
| `issue_type` | dq\_issue\_type | required | unknown\_card, placeholder\_card, duplicate\_deck, invalid\_deck\_size ... |
| `severity` | dq\_severity | required · default 'warning' | info / warning / error (error = record rejected). |
| `details` | jsonb | required · default '{}' | Structured context, e.g. {"card\_name":"A-Asault Core","best\_match":30012506,"score":96}. |
| `created_at` | timestamptz | required · default now() | When the issue was logged. |
| `resolved_at` | timestamptz | optional | When a team member resolved it; NULL = open. |
| `resolution_note` | text | optional | What was done. |

## Enumerated types

Closed value sets are PostgreSQL `ENUM` types, so an invalid value is rejected by the database itself.

| Type | Values | Used in |
| --- | --- | --- |
| card\_kind | monster, spell, trap, skill, token | cards.kind |
| frame\_type | normal, effect, ritual, fusion, synchro, xyz, link, normal\_pendulum, effect\_pendulum, ritual\_pendulum, fusion\_pendulum, synchro\_pendulum, xyz\_pendulum, spell, trap, token, skill | cards.frame\_type |
| monster\_attribute | DARK, LIGHT, EARTH, WATER, FIRE, WIND, DIVINE | cards.attribute |
| game\_format | tcg, ocg, goat, master\_duel, genesys, other (first version: tcg = TCG Advanced only) | banlists, tournaments, decks, user\_preferences |
| ban\_status | forbidden, limited, semi\_limited | banlist\_entries.status |
| deck\_section | main, extra, side | deck\_cards, recommendation\_items |
| deck\_origin | tournament, community, user, generated | decks.origin |
| event\_tier | world\_championship, wcq\_national, wcq\_regional, ycs, regional, locals, online, other | tournaments.tier |
| source\_kind | api, scrape, file\_import, manual | data\_sources.kind |
| source\_terms\_status | pending\_review, approved, restricted, rejected | data\_sources.terms\_status |
| price\_vendor | cardmarket, tcgplayer, ebay, amazon, coolstuffinc | card\_prices.vendor |
| user\_role | player, admin | users.role |
| playstyle | any, combo, control, midrange, stun, beatdown, burn | user\_preferences.playstyle |
| card\_rule | never\_recommend, prefer | user\_card\_rules.rule |
| rec\_mode | complete, improve | recommendation\_runs.mode |
| rec\_action | add, swap | recommendation\_items.action |
| run\_status | queued, running, succeeded, failed | recommendation\_runs, ingestion\_runs |
| feedback\_verdict | accepted, rejected, saved\_for\_later | recommendation\_feedback.verdict |
| model\_type | card\_embedding, text\_embedding, deck\_encoder, ranker, deck\_clustering, card\_clustering, card\_communities, cooccurrence\_stats, deck\_completion | model\_versions.model\_type |
| cluster\_target | deck, card | clusters.target |
| dq\_issue\_type | unknown\_card, ambiguous\_card\_name, placeholder\_card, duplicate\_deck, invalid\_deck\_size, invalid\_copy\_count, missing\_field, schema\_violation, banlist\_conflict | data\_quality\_issues.issue\_type |
| dq\_severity | info, warning, error | data\_quality\_issues.severity |

## Views, indexes and key constraints

**Views** turn game rules and meta statistics into queries the API can call directly:

| View | Type | What it returns | Used by |
| --- | --- | --- | --- |
| `v_deck_summary` | view | Card count per deck section (main, extra, side) | Deck builder, analysis |
| `v_deck_legality` | view | Section sizes, copy violations (copies across all sections vs the ban-list limit, unlisted = 3), section violations (extra-deck cards in main and the reverse), `is_legal` for a finished deck (main 40–60, extra ≤ 15, side ≤ 15, no violations) and `is_valid_partial` for an unfinished deck the engine may complete (main ≤ 60, extra ≤ 15, side ≤ 15, no violations) | Import, LegalityService, engine step 4 |
| `mv_card_meta_stats` | materialized view | Per ban-list period and card: decks with the card, inclusion rate, average copies, top-8 count | Meta explorer, ranker features; refreshed after each ETL run |

**Indexes** beyond primary keys and unique constraints:

| Index | On | Serves |
| --- | --- | --- |
| GIN trigram | cards.name | Fuzzy card search and autocomplete |
| GIN full-text | cards.search\_tsv | Search inside effect text |
| HNSW (cosine) | card\_embeddings, card\_text\_embeddings, deck\_embeddings | Nearest-neighbour search in engine step 3 |
| B-tree | deck\_cards.card\_id | "Which decks play this card" |
| B-tree | decks (format, event\_date) | Time-based training splits |
| B-tree | decks.tournament\_id; decks.owner\_user\_id (partial) | Event pages; "my decks" |
| B-tree | recommendation\_runs (deck\_id, created\_at DESC) | Latest results for a deck |
| Partial unique | model\_versions (model\_type) WHERE is\_active | One active version per model type |
| Partial unique | card\_images (card\_id) WHERE is\_primary | One default artwork per card |
| Partial unique | decks (content\_hash, tournament\_id) for imported decks | No duplicate decklists |
| Partial | data\_quality\_issues (issue\_type) WHERE resolved\_at IS NULL | Open-issue list in the admin console |

**Row-level rules** enforced by CHECK constraints:

- A user deck must have an owner; an imported deck must have a source.
- A data source can be active only after its terms of use are approved.
- Only tournament decks can be marked as verified results.
- `deck_cards.quantity` is 1–3; `user_collection.quantity` is 1–99.
- Spell and trap rows cannot carry monster fields; `link_rating` only on Link frames.
- A swap suggestion must name the card it replaces, and an add suggestion must not.
- Card pairs are stored once (`card_a_id < card_b_id`); NPMI stays within −1 … 1, probabilities within 0 … 1.
- End dates and finish times cannot precede their start.

All of these were tested on the local instance: each rule rejected a deliberately bad row.

## Sample records

Card rows use real values returned by the YGOPRODeck API on 31 Oct 2026. The ban-list date, user and deck rows are illustrative test data.

**cards**

| card\_id | name | kind | frame\_type | race | attribute | level | link\_rating | atk | def | archetype | is\_extra\_deck |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 80181649 | "A Case for K9" | spell | spell | Continuous | — | — | — | — | — | K9 | false |
| 30012506 | A-Assault Core | monster | effect | Machine | LIGHT | 4 | — | 1900 | 200 | ABC | false |
| 1561110 | ABC-Dragon Buster | monster | fusion | Machine | LIGHT | 8 | — | 3000 | 2800 | ABC | true |
| 4731783 | A Bao A Qu, the Lightless Shadow | monster | link | Fiend | DARK | — | 4 | 2800 | — | — | true |
| 149694341 | ??? (`is_placeholder` = true) | spell | spell | Normal | — | — | — | — | — | — | false |

The last row is the source's placeholder for unrevealed cards in tournament deck profiles. It is kept so imports do not fail, but flagged and excluded from training.

**banlist\_entries** (the API listed "A Case for K9" as Limited in the TCG)

| banlist\_id | card\_id | status | max\_copies |
| --- | --- | --- | --- |
| 1 | 80181649 | limited | 1 |

**deck\_cards** for a test user deck checked against that list

| deck\_id | card\_id | section | quantity | is\_locked |
| --- | --- | --- | --- | --- |
| 1 | 80181649 | main | 2 | true |
| 1 | 30012506 | main | 3 | false |
| 1 | 4731783 | main | 1 | false |
| 1 | 1561110 | extra | 1 | false |

**v\_deck\_legality** for that deck (actual query output)

| deck\_id | main\_count | extra\_count | side\_count | copy\_violations | section\_violations | is\_legal | is\_valid\_partial |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 6 | 1 | 0 | 1 | 1 | false | false |
| 2 | 4 | 1 | 0 | 0 | 0 | false | true |

Deck 1 is the deck above. The view caught both planted errors: two copies of a Limited card, and a Link monster placed in the main deck. Deck 2 is a second test deck with 1 "A Case for K9" and 3 A-Assault Core in the main deck and A Bao A Qu in the extra deck. It is not a finished deck (main under 40), but it breaks no rule, so it is valid input for completion.

## Data quality, lineage and security

| Concern | How the schema handles it |
| --- | --- |
| Permission to use data | Every source is reviewed before loading (`data_sources.terms_status`); a CHECK keeps unreviewed sources inactive. Being visible on a site is not permission to bulk-collect, train on or republish. |
| Validation | ENUM types, NOT NULL, CHECK ranges and foreign keys reject bad rows at the database; Pydantic and pandera validate earlier, in the ETL. |
| Cleaning | Alternate-artwork passcodes resolve to canonical cards through `card_images`; misspelled names are fuzzy-matched; "???" placeholders are flagged with `is_placeholder`; dates are corrected; quantities and deck sections are kept. |
| Missing values | "?" ATK/DEF and absent monster fields are stored as NULL, never as 0; a 0.00 price from the API means "no price", so no row is stored. |
| Duplicates | `content_hash` blocks the same decklist twice per event; `raw_payloads.checksum` skips unchanged source records; natural keys (card\_id, set\_name, (source\_id, external\_id)) are unique. |
| Verified vs general decks | `results_verified` marks decks whose placements come from official or confirmed results; community lists stay `origin = community`. Models can train on both and be evaluated on the verified sample. |
| Leakage between train and test | The split is by `event_date`, and `near_duplicate_group` keeps near-identical lists on the same side. |
| Consistency over time | Every deck and tournament carries its format and the ban list in force; `tcg_release_date` and `event_date` keep training splits free of future data. |
| Rules vs heuristics | Deck size, copies and ban-list limits are hard constraints (`v_deck_legality`). Roles such as starter, extender or hand trap are heuristic cluster labels, never enforced as rules. |
| Lineage | `raw_payloads` keeps the original JSON; `ingestion_run_id` on imported rows points at the job that wrote them; every record keeps its source, date and format; `data_quality_issues` records every rejected or corrected record. |
| Reproducibility | `recommendation_runs` stores the request and the model versions used; `model_versions` links to MLflow runs and artifacts. |
| Permissions | Separate database roles: `app_rw` (API: read all, write user/deck/recommendation tables), `etl_writer` (catalog, tournaments, ingestion), `ml_writer` (domain E), `read_only` (analysis). The API also checks ownership: a user sees only their own decks unless `is_public`. |
| Privacy | Only email and display name are stored per user; passwords as Argon2id hashes; no player names from tournaments are stored. Deleting a user cascades to their data. |
| Secrets | Database URL, JWT key and storage keys live in environment variables, never in the repository. |

The DDL script `DeckMind_schema.sql` creates all types, tables, comments, indexes and views in the order of the domain diagram above.
