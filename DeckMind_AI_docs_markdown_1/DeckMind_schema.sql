-- =====================================================================
-- DeckMind AI  -  PostgreSQL schema (planning draft v0.2, 2026-11-04)
-- v0.2 adds the data-source review, verified results, near-duplicate groups,
-- partial-deck validity and the denoising-autoencoder model type (team research, Nov 2026).
-- Target: PostgreSQL 16+ with the pgvector extension.
-- Six domains: A Card catalog · B Tournaments & decks · C Users
--              D Recommendations · E ML & analytics · F Ingestion & data quality
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS vector;     -- pgvector: embeddings + ANN search
CREATE EXTENSION IF NOT EXISTS pg_trgm;    -- fuzzy card-name search / autocomplete
-- gen_random_uuid() is built into PostgreSQL 13+

-- ---------------------------------------------------------------------
-- Enumerated types
-- ---------------------------------------------------------------------
CREATE TYPE card_kind         AS ENUM ('monster','spell','trap','skill','token');
CREATE TYPE frame_type        AS ENUM ('normal','effect','ritual','fusion','synchro','xyz','link',
                                       'normal_pendulum','effect_pendulum','ritual_pendulum',
                                       'fusion_pendulum','synchro_pendulum','xyz_pendulum',
                                       'spell','trap','token','skill');
CREATE TYPE monster_attribute AS ENUM ('DARK','LIGHT','EARTH','WATER','FIRE','WIND','DIVINE');
CREATE TYPE game_format       AS ENUM ('tcg','ocg','goat','master_duel','genesys','other');  -- MVP: tcg (TCG Advanced) only
CREATE TYPE ban_status        AS ENUM ('forbidden','limited','semi_limited');
CREATE TYPE deck_section      AS ENUM ('main','extra','side');
CREATE TYPE deck_origin       AS ENUM ('tournament','community','user','generated');
CREATE TYPE event_tier        AS ENUM ('world_championship','wcq_national','wcq_regional','ycs',
                                       'regional','locals','online','other');
CREATE TYPE source_kind       AS ENUM ('api','scrape','file_import','manual');
CREATE TYPE source_terms_status AS ENUM ('pending_review','approved','restricted','rejected');
CREATE TYPE price_vendor      AS ENUM ('cardmarket','tcgplayer','ebay','amazon','coolstuffinc');
CREATE TYPE user_role         AS ENUM ('player','admin');
CREATE TYPE playstyle         AS ENUM ('any','combo','control','midrange','stun','beatdown','burn');
CREATE TYPE card_rule         AS ENUM ('never_recommend','prefer');
CREATE TYPE rec_mode          AS ENUM ('complete','improve');
CREATE TYPE rec_action        AS ENUM ('add','swap');
CREATE TYPE run_status        AS ENUM ('queued','running','succeeded','failed');
CREATE TYPE feedback_verdict  AS ENUM ('accepted','rejected','saved_for_later');
CREATE TYPE model_type        AS ENUM ('card_embedding','text_embedding','deck_encoder','ranker',
                                       'deck_clustering','card_clustering','card_communities',
                                       'cooccurrence_stats','deck_completion');
CREATE TYPE cluster_target    AS ENUM ('deck','card');
CREATE TYPE dq_issue_type     AS ENUM ('unknown_card','ambiguous_card_name','placeholder_card',
                                       'duplicate_deck','invalid_deck_size','invalid_copy_count',
                                       'missing_field','schema_violation','banlist_conflict');
CREATE TYPE dq_severity       AS ENUM ('info','warning','error');

-- =====================================================================
-- F. INGESTION & DATA QUALITY  (created first: other tables point here for lineage)
-- =====================================================================
CREATE TABLE data_sources (
  source_id     smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name          text        NOT NULL UNIQUE,
  kind          source_kind NOT NULL,
  base_url      text,
  provides      text[]      NOT NULL DEFAULT '{}',
  terms_status  source_terms_status NOT NULL DEFAULT 'pending_review',
  terms_reviewed_on date,
  terms_notes   text,
  is_active     boolean     NOT NULL DEFAULT false,
  created_at    timestamptz NOT NULL DEFAULT now(),
  CHECK (NOT is_active OR terms_status = 'approved')
);
COMMENT ON TABLE  data_sources IS 'Every external origin of data (API, site, file import), with its terms of use.';
COMMENT ON COLUMN data_sources.source_id   IS 'Surrogate key.';
COMMENT ON COLUMN data_sources.name        IS 'Human name, e.g. "YGOPRODeck API v7".';
COMMENT ON COLUMN data_sources.kind        IS 'How we get data from it: api, scrape, file_import, manual.';
COMMENT ON COLUMN data_sources.base_url    IS 'Root URL of the source.';
COMMENT ON COLUMN data_sources.provides    IS 'What the source supplies: {cards, decks, tournaments, banlists, rulings}.';
COMMENT ON COLUMN data_sources.terms_status IS 'Result of the terms-of-use review: pending_review, approved, restricted, rejected. Being visible on a site is not permission to bulk-collect, train on or republish.';
COMMENT ON COLUMN data_sources.terms_reviewed_on IS 'Date the team last checked the terms of use.';
COMMENT ON COLUMN data_sources.terms_notes IS 'Rate limits and usage rules we must respect (e.g. 20 req/s, no image hotlinking), and what the review allowed.';
COMMENT ON COLUMN data_sources.is_active   IS 'True = polled by the scheduler. Allowed only once terms_status = approved (CHECK).';
COMMENT ON COLUMN data_sources.created_at  IS 'Row creation time.';

CREATE TABLE ingestion_runs (
  ingestion_run_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_id        smallint    NOT NULL REFERENCES data_sources(source_id),
  job_name         text        NOT NULL,
  status           run_status  NOT NULL DEFAULT 'queued',
  source_version   text,
  started_at       timestamptz NOT NULL DEFAULT now(),
  finished_at      timestamptz,
  records_fetched  integer     NOT NULL DEFAULT 0 CHECK (records_fetched  >= 0),
  records_upserted integer     NOT NULL DEFAULT 0 CHECK (records_upserted >= 0),
  records_rejected integer     NOT NULL DEFAULT 0 CHECK (records_rejected >= 0),
  error_message    text,
  CHECK (finished_at IS NULL OR finished_at >= started_at)
);
COMMENT ON TABLE  ingestion_runs IS 'One row per ETL job execution: the lineage anchor for every imported row.';
COMMENT ON COLUMN ingestion_runs.ingestion_run_id IS 'Surrogate key.';
COMMENT ON COLUMN ingestion_runs.source_id        IS 'FK → data_sources.';
COMMENT ON COLUMN ingestion_runs.job_name         IS 'cards_full_sync, banlist_import, decks_weekly, images_sync, ...';
COMMENT ON COLUMN ingestion_runs.status           IS 'queued / running / succeeded / failed.';
COMMENT ON COLUMN ingestion_runs.source_version   IS 'Version reported by the source (YGOPRODeck checkDBVer.php) so unchanged data is skipped.';
COMMENT ON COLUMN ingestion_runs.started_at       IS 'Job start time.';
COMMENT ON COLUMN ingestion_runs.finished_at      IS 'Job end time; NULL while running.';
COMMENT ON COLUMN ingestion_runs.records_fetched  IS 'Records read from the source.';
COMMENT ON COLUMN ingestion_runs.records_upserted IS 'Records inserted or updated in normalized tables.';
COMMENT ON COLUMN ingestion_runs.records_rejected IS 'Records that failed validation (details in data_quality_issues).';
COMMENT ON COLUMN ingestion_runs.error_message    IS 'Failure reason when status = failed.';

CREATE TABLE raw_payloads (
  raw_id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ingestion_run_id bigint      NOT NULL REFERENCES ingestion_runs(ingestion_run_id) ON DELETE CASCADE,
  entity_type      text        NOT NULL CHECK (entity_type IN ('card','card_set','banlist','tournament','deck')),
  external_id      text        NOT NULL,
  payload          jsonb       NOT NULL,
  checksum         char(64)    NOT NULL,
  fetched_at       timestamptz NOT NULL DEFAULT now(),
  UNIQUE (entity_type, external_id, checksum)
);
COMMENT ON TABLE  raw_payloads IS 'Untouched source JSON ("landing zone"). Lets us re-run cleaning without re-calling the API.';
COMMENT ON COLUMN raw_payloads.raw_id           IS 'Surrogate key.';
COMMENT ON COLUMN raw_payloads.ingestion_run_id IS 'FK → ingestion_runs.';
COMMENT ON COLUMN raw_payloads.entity_type      IS 'card, card_set, banlist, tournament, deck.';
COMMENT ON COLUMN raw_payloads.external_id      IS 'The record id at the source.';
COMMENT ON COLUMN raw_payloads.payload          IS 'Full JSON as received.';
COMMENT ON COLUMN raw_payloads.checksum         IS 'SHA-256 of the payload; same checksum = nothing changed.';
COMMENT ON COLUMN raw_payloads.fetched_at       IS 'Download time.';

CREATE TABLE data_quality_issues (
  issue_id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ingestion_run_id bigint        NOT NULL REFERENCES ingestion_runs(ingestion_run_id) ON DELETE CASCADE,
  raw_id           bigint        REFERENCES raw_payloads(raw_id) ON DELETE SET NULL,
  entity_type      text          NOT NULL,
  external_id      text,
  issue_type       dq_issue_type NOT NULL,
  severity         dq_severity   NOT NULL DEFAULT 'warning',
  details          jsonb         NOT NULL DEFAULT '{}',
  created_at       timestamptz   NOT NULL DEFAULT now(),
  resolved_at      timestamptz,
  resolution_note  text
);
COMMENT ON TABLE  data_quality_issues IS 'Problems found during validation and cleaning; reviewed in the admin panel.';
COMMENT ON COLUMN data_quality_issues.issue_id         IS 'Surrogate key.';
COMMENT ON COLUMN data_quality_issues.ingestion_run_id IS 'FK → ingestion_runs: the run that found it.';
COMMENT ON COLUMN data_quality_issues.raw_id           IS 'FK → raw_payloads: the offending raw record, if any.';
COMMENT ON COLUMN data_quality_issues.entity_type      IS 'card, deck, tournament, banlist ...';
COMMENT ON COLUMN data_quality_issues.external_id      IS 'Source id of the record with the problem.';
COMMENT ON COLUMN data_quality_issues.issue_type       IS 'unknown_card, placeholder_card, duplicate_deck, invalid_deck_size ...';
COMMENT ON COLUMN data_quality_issues.severity         IS 'info / warning / error (error = record rejected).';
COMMENT ON COLUMN data_quality_issues.details          IS 'Structured context, e.g. {"card_name":"A-Asault Core","best_match":30012506,"score":96}.';
COMMENT ON COLUMN data_quality_issues.created_at       IS 'When the issue was logged.';
COMMENT ON COLUMN data_quality_issues.resolved_at      IS 'When a team member resolved it; NULL = open.';
COMMENT ON COLUMN data_quality_issues.resolution_note  IS 'What was done.';

-- =====================================================================
-- A. CARD CATALOG
-- =====================================================================
CREATE TABLE archetypes (
  archetype_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name         text        NOT NULL UNIQUE,
  created_at   timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  archetypes IS 'Official card families (e.g. "K9", "ABC"), from YGOPRODeck archetypes.php.';
COMMENT ON COLUMN archetypes.archetype_id IS 'Surrogate key.';
COMMENT ON COLUMN archetypes.name         IS 'Archetype name as published by the source.';
COMMENT ON COLUMN archetypes.created_at   IS 'Row creation time.';

CREATE TABLE cards (
  card_id          integer           PRIMARY KEY,
  konami_id        integer           UNIQUE,
  name             text              NOT NULL UNIQUE,
  kind             card_kind         NOT NULL,
  frame_type       frame_type        NOT NULL,
  type_line        text              NOT NULL,
  race             text,
  attribute        monster_attribute,
  level            smallint          CHECK (level BETWEEN 0 AND 13),
  link_rating      smallint          CHECK (link_rating BETWEEN 1 AND 8),
  link_markers     text[],
  atk              smallint          CHECK (atk >= 0),
  def              smallint          CHECK (def >= 0),
  pendulum_scale   smallint          CHECK (pendulum_scale BETWEEN 0 AND 13),
  archetype_id     integer           REFERENCES archetypes(archetype_id),
  description      text              NOT NULL,
  is_extra_deck    boolean GENERATED ALWAYS AS (frame_type IN ('fusion','synchro','xyz','link',
                                       'fusion_pendulum','synchro_pendulum','xyz_pendulum')) STORED,
  is_placeholder   boolean           NOT NULL DEFAULT false,
  tcg_release_date date,
  ocg_release_date date,
  search_tsv       tsvector GENERATED ALWAYS AS
                     (to_tsvector('english', name || ' ' || description)) STORED,
  last_ingestion_run_id bigint       REFERENCES ingestion_runs(ingestion_run_id),
  created_at       timestamptz       NOT NULL DEFAULT now(),
  updated_at       timestamptz       NOT NULL DEFAULT now(),
  CHECK (kind = 'monster' OR (attribute IS NULL AND level IS NULL AND atk IS NULL
                              AND def IS NULL AND link_rating IS NULL)),
  CHECK (link_rating IS NULL OR frame_type = 'link')
);
COMMENT ON TABLE  cards IS 'One row per unique card (canonical passcode). Core reference table for everything else.';
COMMENT ON COLUMN cards.card_id          IS 'Canonical 8-digit passcode = YGOPRODeck "id". Natural key, used in .ydk files.';
COMMENT ON COLUMN cards.konami_id        IS 'Konami database id (misc_info.konami_id).';
COMMENT ON COLUMN cards.name             IS 'English card name.';
COMMENT ON COLUMN cards.kind             IS 'monster / spell / trap / skill / token.';
COMMENT ON COLUMN cards.frame_type       IS 'API frameType: normal, effect, fusion, synchro, xyz, link, *_pendulum, spell, trap ...';
COMMENT ON COLUMN cards.type_line        IS 'API "type" text, e.g. "Union Effect Monster", "Spell Card".';
COMMENT ON COLUMN cards.race             IS 'Monster type (Fiend, Machine ...) or Spell/Trap subtype (Continuous, Quick-Play, Field ...).';
COMMENT ON COLUMN cards.attribute        IS 'Monsters only: DARK, LIGHT, EARTH, WATER, FIRE, WIND, DIVINE.';
COMMENT ON COLUMN cards.level            IS 'Level or Rank (0-13); NULL for Link monsters and non-monsters.';
COMMENT ON COLUMN cards.link_rating      IS 'Link rating (API linkval); Link monsters only.';
COMMENT ON COLUMN cards.link_markers     IS 'Arrow directions, e.g. {Top,Bottom-Left}; Link monsters only.';
COMMENT ON COLUMN cards.atk              IS 'ATK; NULL when printed as "?" or not a monster.';
COMMENT ON COLUMN cards.def              IS 'DEF; NULL for Link monsters, "?" or non-monsters.';
COMMENT ON COLUMN cards.pendulum_scale   IS 'Pendulum scale (API scale).';
COMMENT ON COLUMN cards.archetype_id     IS 'FK → archetypes; NULL if the card belongs to none.';
COMMENT ON COLUMN cards.description      IS 'Full effect / flavour text. Input to text embeddings.';
COMMENT ON COLUMN cards.is_extra_deck    IS 'Generated: true for Fusion/Synchro/Xyz/Link frames. Used by the legality check.';
COMMENT ON COLUMN cards.is_placeholder   IS 'True for the source''s "???" placeholder used in unrevealed tournament lists; excluded from training.';
COMMENT ON COLUMN cards.tcg_release_date IS 'First TCG release (misc_info.tcg_date). Needed for time-correct training data.';
COMMENT ON COLUMN cards.ocg_release_date IS 'First OCG release (misc_info.ocg_date).';
COMMENT ON COLUMN cards.search_tsv       IS 'Generated full-text vector over name + description for card search.';
COMMENT ON COLUMN cards.last_ingestion_run_id IS 'FK → ingestion_runs: last sync that touched this row (lineage).';
COMMENT ON COLUMN cards.created_at       IS 'Row creation time.';
COMMENT ON COLUMN cards.updated_at       IS 'Last change (errata, new archetype tag ...).';

CREATE TABLE card_images (
  image_id      integer     PRIMARY KEY,
  card_id       integer     NOT NULL REFERENCES cards(card_id) ON DELETE CASCADE,
  is_primary    boolean     NOT NULL DEFAULT false,
  source_url    text        NOT NULL,
  storage_key   text,
  storage_key_small   text,
  storage_key_cropped text,
  downloaded_at timestamptz
);
CREATE UNIQUE INDEX card_images_one_primary ON card_images(card_id) WHERE is_primary;
COMMENT ON TABLE  card_images IS 'Artworks per card. image_id is also the passcode of an alternate artwork, so this table resolves alt-art ids in imported decks.';
COMMENT ON COLUMN card_images.image_id            IS 'YGOPRODeck card_images.id (equals card_id for the original art).';
COMMENT ON COLUMN card_images.card_id             IS 'FK → cards: the canonical card.';
COMMENT ON COLUMN card_images.is_primary          IS 'True for the default artwork (one per card).';
COMMENT ON COLUMN card_images.source_url          IS 'Original image URL; downloaded once, never hot-linked.';
COMMENT ON COLUMN card_images.storage_key         IS 'Path of our copy in object storage (full size).';
COMMENT ON COLUMN card_images.storage_key_small   IS 'Path of the small thumbnail copy.';
COMMENT ON COLUMN card_images.storage_key_cropped IS 'Path of the cropped-art copy.';
COMMENT ON COLUMN card_images.downloaded_at       IS 'When our copy was made; NULL = still to download.';

CREATE TABLE card_sets (
  set_id           integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  set_name         text    NOT NULL UNIQUE,
  set_code         text,
  num_cards        integer CHECK (num_cards >= 0),
  tcg_release_date date
);
COMMENT ON TABLE  card_sets IS 'Products / booster sets (cardsets.php).';
COMMENT ON COLUMN card_sets.set_id           IS 'Surrogate key.';
COMMENT ON COLUMN card_sets.set_name         IS 'Set name, e.g. "Metal Raiders".';
COMMENT ON COLUMN card_sets.set_code         IS 'Set prefix, e.g. "MRD".';
COMMENT ON COLUMN card_sets.num_cards        IS 'Number of cards in the set.';
COMMENT ON COLUMN card_sets.tcg_release_date IS 'TCG release date.';

CREATE TABLE card_printings (
  printing_id  integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  card_id      integer NOT NULL REFERENCES cards(card_id) ON DELETE CASCADE,
  set_id       integer NOT NULL REFERENCES card_sets(set_id) ON DELETE CASCADE,
  print_code   text    NOT NULL,
  rarity       text    NOT NULL,
  rarity_code  text,
  UNIQUE (card_id, set_id, print_code, rarity)
);
COMMENT ON TABLE  card_printings IS 'Junction cards ⇄ card_sets: which card was printed in which set, at which rarity.';
COMMENT ON COLUMN card_printings.printing_id IS 'Surrogate key.';
COMMENT ON COLUMN card_printings.card_id     IS 'FK → cards.';
COMMENT ON COLUMN card_printings.set_id      IS 'FK → card_sets.';
COMMENT ON COLUMN card_printings.print_code  IS 'Printed code, e.g. "MRD-098".';
COMMENT ON COLUMN card_printings.rarity      IS 'e.g. "Common", "Starlight Rare".';
COMMENT ON COLUMN card_printings.rarity_code IS 'e.g. "(StR)".';

CREATE TABLE card_prices (
  price_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  card_id     integer       NOT NULL REFERENCES cards(card_id) ON DELETE CASCADE,
  vendor      price_vendor  NOT NULL,
  price       numeric(10,2) NOT NULL CHECK (price >= 0),
  currency    char(3)       NOT NULL,
  captured_on date          NOT NULL,
  UNIQUE (card_id, vendor, captured_on)
);
COMMENT ON TABLE  card_prices IS 'Price history per card and vendor (API card_prices). Feeds the budget extension.';
COMMENT ON COLUMN card_prices.price_id    IS 'Surrogate key.';
COMMENT ON COLUMN card_prices.card_id     IS 'FK → cards.';
COMMENT ON COLUMN card_prices.vendor      IS 'cardmarket, tcgplayer, ebay, amazon, coolstuffinc.';
COMMENT ON COLUMN card_prices.price       IS 'Lowest listed price; 0.00 from the API is stored as missing (row skipped).';
COMMENT ON COLUMN card_prices.currency    IS 'ISO 4217 code: EUR for cardmarket, USD for the others.';
COMMENT ON COLUMN card_prices.captured_on IS 'Snapshot date.';

CREATE TABLE banlists (
  banlist_id     integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  format         game_format NOT NULL,
  effective_date date        NOT NULL,
  source_url     text,
  notes          text,
  UNIQUE (format, effective_date)
);
COMMENT ON TABLE  banlists IS 'Forbidden & Limited lists over time. Each list is valid from effective_date until the next one of the same format.';
COMMENT ON COLUMN banlists.banlist_id     IS 'Surrogate key.';
COMMENT ON COLUMN banlists.format         IS 'tcg, ocg, goat, master_duel ...';
COMMENT ON COLUMN banlists.effective_date IS 'First day the list applies.';
COMMENT ON COLUMN banlists.source_url     IS 'Where the list was published.';
COMMENT ON COLUMN banlists.notes          IS 'Free text.';

CREATE TABLE banlist_entries (
  banlist_id integer    NOT NULL REFERENCES banlists(banlist_id) ON DELETE CASCADE,
  card_id    integer    NOT NULL REFERENCES cards(card_id),
  status     ban_status NOT NULL,
  max_copies smallint GENERATED ALWAYS AS
               (CASE status WHEN 'forbidden' THEN 0 WHEN 'limited' THEN 1 ELSE 2 END) STORED,
  PRIMARY KEY (banlist_id, card_id)
);
COMMENT ON TABLE  banlist_entries IS 'Junction banlists ⇄ cards. A card not listed is Unlimited (3 copies).';
COMMENT ON COLUMN banlist_entries.banlist_id IS 'FK → banlists.';
COMMENT ON COLUMN banlist_entries.card_id    IS 'FK → cards.';
COMMENT ON COLUMN banlist_entries.status     IS 'forbidden / limited / semi_limited.';
COMMENT ON COLUMN banlist_entries.max_copies IS 'Generated: 0, 1 or 2. Read directly by the legality check.';

-- =====================================================================
-- C. USERS  (before decks, because user decks point to users)
-- =====================================================================
CREATE TABLE users (
  user_id       uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  email         text        NOT NULL,
  password_hash text        NOT NULL,
  display_name  text        NOT NULL,
  role          user_role   NOT NULL DEFAULT 'player',
  is_active     boolean     NOT NULL DEFAULT true,
  created_at    timestamptz NOT NULL DEFAULT now(),
  last_login_at timestamptz,
  CHECK (email LIKE '%_@_%')
);
CREATE UNIQUE INDEX users_email_lower_uq ON users (lower(email));
COMMENT ON TABLE  users IS 'Registered accounts. The only personal data we keep is email + display name.';
COMMENT ON COLUMN users.user_id       IS 'UUID key (not guessable in URLs).';
COMMENT ON COLUMN users.email         IS 'Login; unique case-insensitively.';
COMMENT ON COLUMN users.password_hash IS 'Argon2id hash. Plain passwords are never stored or logged.';
COMMENT ON COLUMN users.display_name  IS 'Public nickname.';
COMMENT ON COLUMN users.role          IS 'player or admin (admin panel, ingestion, model activation).';
COMMENT ON COLUMN users.is_active     IS 'Soft-disable an account.';
COMMENT ON COLUMN users.created_at    IS 'Registration time.';
COMMENT ON COLUMN users.last_login_at IS 'Last successful login.';

CREATE TABLE user_preferences (
  user_id          uuid          PRIMARY KEY REFERENCES users(user_id) ON DELETE CASCADE,
  preferred_format game_format   NOT NULL DEFAULT 'tcg',
  playstyle        playstyle     NOT NULL DEFAULT 'any',
  budget_limit     numeric(10,2) CHECK (budget_limit >= 0),
  budget_currency  char(3)       NOT NULL DEFAULT 'USD',
  owned_cards_only boolean       NOT NULL DEFAULT false,
  extra            jsonb         NOT NULL DEFAULT '{}',
  updated_at       timestamptz   NOT NULL DEFAULT now()
);
COMMENT ON TABLE  user_preferences IS '1:1 with users. Defaults applied to every recommendation request.';
COMMENT ON COLUMN user_preferences.user_id          IS 'PK and FK → users.';
COMMENT ON COLUMN user_preferences.preferred_format IS 'Default format for legality checks.';
COMMENT ON COLUMN user_preferences.playstyle        IS 'any, combo, control, midrange, stun, beatdown, burn.';
COMMENT ON COLUMN user_preferences.budget_limit     IS 'Max spend on recommended cards; NULL = no limit.';
COMMENT ON COLUMN user_preferences.budget_currency  IS 'ISO 4217 currency of budget_limit.';
COMMENT ON COLUMN user_preferences.owned_cards_only IS 'True = only recommend cards in user_collection.';
COMMENT ON COLUMN user_preferences.extra            IS 'Room for later options (going first/second bias, language ...).';
COMMENT ON COLUMN user_preferences.updated_at       IS 'Last change.';

CREATE TABLE user_collection (
  user_id  uuid        NOT NULL REFERENCES users(user_id) ON DELETE CASCADE,
  card_id  integer     NOT NULL REFERENCES cards(card_id),
  quantity smallint    NOT NULL CHECK (quantity BETWEEN 1 AND 99),
  added_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, card_id)
);
COMMENT ON TABLE  user_collection IS 'Junction users ⇄ cards: the cards a player owns.';
COMMENT ON COLUMN user_collection.user_id  IS 'FK → users.';
COMMENT ON COLUMN user_collection.card_id  IS 'FK → cards.';
COMMENT ON COLUMN user_collection.quantity IS 'Copies owned.';
COMMENT ON COLUMN user_collection.added_at IS 'When it was added.';

CREATE TABLE user_card_rules (
  user_id    uuid        NOT NULL REFERENCES users(user_id) ON DELETE CASCADE,
  card_id    integer     NOT NULL REFERENCES cards(card_id),
  rule       card_rule   NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, card_id)
);
COMMENT ON TABLE  user_card_rules IS 'Junction users ⇄ cards: personal never/prefer rules used as filters and ranking features.';
COMMENT ON COLUMN user_card_rules.user_id    IS 'FK → users.';
COMMENT ON COLUMN user_card_rules.card_id    IS 'FK → cards.';
COMMENT ON COLUMN user_card_rules.rule       IS 'never_recommend or prefer.';
COMMENT ON COLUMN user_card_rules.created_at IS 'When the rule was set.';

-- =====================================================================
-- B. TOURNAMENTS & DECKS
-- =====================================================================
CREATE TABLE tournaments (
  tournament_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source_id     smallint    NOT NULL REFERENCES data_sources(source_id),
  external_id   text        NOT NULL,
  name          text        NOT NULL,
  tier          event_tier  NOT NULL DEFAULT 'other',
  format        game_format NOT NULL DEFAULT 'tcg',
  banlist_id    integer     REFERENCES banlists(banlist_id),
  country_code  char(2),
  start_date    date        NOT NULL,
  end_date      date,
  player_count  integer     CHECK (player_count > 0),
  url           text,
  ingestion_run_id bigint   REFERENCES ingestion_runs(ingestion_run_id),
  UNIQUE (source_id, external_id),
  CHECK (end_date IS NULL OR end_date >= start_date)
);
COMMENT ON TABLE  tournaments IS 'Competitive events whose top decks form the training data.';
COMMENT ON COLUMN tournaments.tournament_id IS 'Surrogate key.';
COMMENT ON COLUMN tournaments.source_id     IS 'FK → data_sources.';
COMMENT ON COLUMN tournaments.external_id   IS 'Event id at the source (unique per source).';
COMMENT ON COLUMN tournaments.name          IS 'Event name.';
COMMENT ON COLUMN tournaments.tier          IS 'world_championship, wcq_national, ycs, regional, locals, online ... Used to weight decks.';
COMMENT ON COLUMN tournaments.format        IS 'Game format played.';
COMMENT ON COLUMN tournaments.banlist_id    IS 'FK → banlists: the list in force on start_date.';
COMMENT ON COLUMN tournaments.country_code  IS 'ISO 3166-1 alpha-2 country.';
COMMENT ON COLUMN tournaments.start_date    IS 'First day of the event.';
COMMENT ON COLUMN tournaments.end_date      IS 'Last day of the event.';
COMMENT ON COLUMN tournaments.player_count  IS 'Attendance, when published.';
COMMENT ON COLUMN tournaments.url           IS 'Coverage page.';
COMMENT ON COLUMN tournaments.ingestion_run_id IS 'FK → ingestion_runs (lineage).';

CREATE TABLE decks (
  deck_id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  origin                 deck_origin NOT NULL,
  owner_user_id          uuid        REFERENCES users(user_id) ON DELETE CASCADE,
  source_id              smallint    REFERENCES data_sources(source_id),
  external_id            text,
  tournament_id          bigint      REFERENCES tournaments(tournament_id),
  parent_deck_id         bigint      REFERENCES decks(deck_id) ON DELETE SET NULL,
  name                   text        NOT NULL,
  source_archetype_label text,
  placement              text,
  placement_rank         smallint    CHECK (placement_rank >= 1),
  format                 game_format NOT NULL DEFAULT 'tcg',
  banlist_id             integer     REFERENCES banlists(banlist_id),
  event_date             date,
  is_public              boolean     NOT NULL DEFAULT false,
  results_verified       boolean     NOT NULL DEFAULT false,
  content_hash           char(64)    NOT NULL,
  near_duplicate_group   bigint,
  ingestion_run_id       bigint      REFERENCES ingestion_runs(ingestion_run_id),
  created_at             timestamptz NOT NULL DEFAULT now(),
  updated_at             timestamptz NOT NULL DEFAULT now(),
  UNIQUE (source_id, external_id),
  CHECK (origin <> 'user' OR owner_user_id IS NOT NULL),
  CHECK (origin NOT IN ('tournament','community') OR source_id IS NOT NULL),
  CHECK (NOT results_verified OR origin = 'tournament')
);
CREATE UNIQUE INDEX decks_dedupe_uq ON decks (content_hash, tournament_id)
  WHERE origin IN ('tournament','community');
COMMENT ON TABLE  decks IS 'Every deck in one table, whatever its origin: tournament lists (training data), user decks, and generated improved versions.';
COMMENT ON COLUMN decks.deck_id                IS 'Surrogate key.';
COMMENT ON COLUMN decks.origin                 IS 'tournament, community, user, generated.';
COMMENT ON COLUMN decks.owner_user_id          IS 'FK → users; required when origin = user.';
COMMENT ON COLUMN decks.source_id              IS 'FK → data_sources; required for imported decks.';
COMMENT ON COLUMN decks.external_id            IS 'Deck id at the source.';
COMMENT ON COLUMN decks.tournament_id          IS 'FK → tournaments; NULL for user decks.';
COMMENT ON COLUMN decks.parent_deck_id         IS 'FK → decks (self): the deck this version was derived from (accepted recommendations).';
COMMENT ON COLUMN decks.name                   IS 'Deck title.';
COMMENT ON COLUMN decks.source_archetype_label IS 'Archetype as labelled by the source (noisy); compared with our clusters (ARI/NMI).';
COMMENT ON COLUMN decks.placement              IS 'Result text, e.g. "Top 8".';
COMMENT ON COLUMN decks.placement_rank         IS 'Numeric best rank (1, 2, 4, 8 ...) used as a sample weight.';
COMMENT ON COLUMN decks.format                 IS 'Format the deck is built for.';
COMMENT ON COLUMN decks.banlist_id             IS 'FK → banlists: list the deck is checked against.';
COMMENT ON COLUMN decks.event_date             IS 'Date played; drives the time-based train/test split.';
COMMENT ON COLUMN decks.is_public              IS 'User decks: visible to others or private.';
COMMENT ON COLUMN decks.results_verified       IS 'True only when the placement comes from an official or verified event result (e.g. Konami YCS coverage). Separates verified competitive decks from general community lists.';
COMMENT ON COLUMN decks.near_duplicate_group   IS 'Decks whose lists are near-identical share one group id (set by the ETL); the time-based train/test split keeps each group on one side.';
COMMENT ON COLUMN decks.content_hash           IS 'SHA-256 of the sorted (section, card_id, qty) list; detects duplicate lists.';
COMMENT ON COLUMN decks.ingestion_run_id       IS 'FK → ingestion_runs (lineage); NULL for user decks.';
COMMENT ON COLUMN decks.created_at             IS 'Row creation time.';
COMMENT ON COLUMN decks.updated_at             IS 'Last edit.';

CREATE TABLE deck_cards (
  deck_id   bigint       NOT NULL REFERENCES decks(deck_id) ON DELETE CASCADE,
  card_id   integer      NOT NULL REFERENCES cards(card_id),
  section   deck_section NOT NULL,
  quantity  smallint     NOT NULL CHECK (quantity BETWEEN 1 AND 3),
  is_locked boolean      NOT NULL DEFAULT false,
  PRIMARY KEY (deck_id, card_id, section)
);
COMMENT ON TABLE  deck_cards IS 'Junction decks ⇄ cards: the content of every deck. The main training table.';
COMMENT ON COLUMN deck_cards.deck_id   IS 'FK → decks.';
COMMENT ON COLUMN deck_cards.card_id   IS 'FK → cards (canonical id; alt-art ids resolved on import).';
COMMENT ON COLUMN deck_cards.section   IS 'main, extra or side.';
COMMENT ON COLUMN deck_cards.quantity  IS 'Copies in this section (1-3). Cross-section totals checked by v_deck_legality.';
COMMENT ON COLUMN deck_cards.is_locked IS 'User decks: the player wants to keep this card; never proposed for a swap.';

-- =====================================================================
-- E. ML & ANALYTICS
-- =====================================================================
CREATE TABLE model_versions (
  model_id             integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  model_type           model_type  NOT NULL,
  version              text        NOT NULL,
  algorithm            text        NOT NULL,
  hyperparams          jsonb       NOT NULL DEFAULT '{}',
  metrics              jsonb       NOT NULL DEFAULT '{}',
  training_data_cutoff date,
  train_deck_count     integer     CHECK (train_deck_count >= 0),
  artifact_uri         text,
  mlflow_run_id        text,
  is_active            boolean     NOT NULL DEFAULT false,
  trained_at           timestamptz,
  created_at           timestamptz NOT NULL DEFAULT now(),
  UNIQUE (model_type, version)
);
CREATE UNIQUE INDEX model_versions_one_active ON model_versions(model_type) WHERE is_active;
COMMENT ON TABLE  model_versions IS 'Registry of every trained model, clustering run and statistics snapshot; mirrors MLflow.';
COMMENT ON COLUMN model_versions.model_id             IS 'Surrogate key.';
COMMENT ON COLUMN model_versions.model_type           IS 'card_embedding, text_embedding, deck_encoder, ranker, deck_clustering, card_clustering, card_communities, cooccurrence_stats, deck_completion (denoising autoencoder).';
COMMENT ON COLUMN model_versions.version              IS 'Semantic or date version, e.g. "2026.11.0".';
COMMENT ON COLUMN model_versions.algorithm            IS 'e.g. "word2vec-sgns", "umap+hdbscan", "lightgbm-lambdarank", "leiden".';
COMMENT ON COLUMN model_versions.hyperparams          IS 'Settings used, e.g. {"dim":128,"window":60,"min_cluster_size":15}.';
COMMENT ON COLUMN model_versions.metrics              IS 'Offline results, e.g. {"recall@10":..., "ndcg@10":..., "silhouette":...}.';
COMMENT ON COLUMN model_versions.training_data_cutoff IS 'Latest event_date included in training.';
COMMENT ON COLUMN model_versions.train_deck_count     IS 'Decks used for training.';
COMMENT ON COLUMN model_versions.artifact_uri         IS 'Object-storage path of the model file.';
COMMENT ON COLUMN model_versions.mlflow_run_id        IS 'Link to the MLflow run.';
COMMENT ON COLUMN model_versions.is_active            IS 'The version the API serves; at most one per model_type.';
COMMENT ON COLUMN model_versions.trained_at           IS 'Training end time.';
COMMENT ON COLUMN model_versions.created_at           IS 'Row creation time.';

CREATE TABLE card_embeddings (
  card_id   integer     NOT NULL REFERENCES cards(card_id) ON DELETE CASCADE,
  model_id  integer     NOT NULL REFERENCES model_versions(model_id) ON DELETE CASCADE,
  embedding vector(128) NOT NULL,
  PRIMARY KEY (card_id, model_id)
);
COMMENT ON TABLE  card_embeddings IS 'Behavioural card vectors learned from deck co-membership (Item2Vec / GNN). Cards played together sit close.';
COMMENT ON COLUMN card_embeddings.card_id   IS 'FK → cards.';
COMMENT ON COLUMN card_embeddings.model_id  IS 'FK → model_versions (model_type = card_embedding).';
COMMENT ON COLUMN card_embeddings.embedding IS '128-dim pgvector; HNSW index for cosine search.';

CREATE TABLE card_text_embeddings (
  card_id   integer     NOT NULL REFERENCES cards(card_id) ON DELETE CASCADE,
  model_id  integer     NOT NULL REFERENCES model_versions(model_id) ON DELETE CASCADE,
  embedding vector(384) NOT NULL,
  PRIMARY KEY (card_id, model_id)
);
COMMENT ON TABLE  card_text_embeddings IS 'Semantic vectors of card effect text (sentence-transformers). Covers new cards with no deck history (cold start).';
COMMENT ON COLUMN card_text_embeddings.card_id   IS 'FK → cards.';
COMMENT ON COLUMN card_text_embeddings.model_id  IS 'FK → model_versions (model_type = text_embedding).';
COMMENT ON COLUMN card_text_embeddings.embedding IS '384-dim pgvector (all-MiniLM-L6-v2 output size).';

CREATE TABLE deck_embeddings (
  deck_id   bigint      NOT NULL REFERENCES decks(deck_id) ON DELETE CASCADE,
  model_id  integer     NOT NULL REFERENCES model_versions(model_id) ON DELETE CASCADE,
  embedding vector(128) NOT NULL,
  PRIMARY KEY (deck_id, model_id)
);
COMMENT ON TABLE  deck_embeddings IS 'One vector per deck (pooled card vectors or a set encoder). Input to deck clustering and similar-deck search.';
COMMENT ON COLUMN deck_embeddings.deck_id   IS 'FK → decks.';
COMMENT ON COLUMN deck_embeddings.model_id  IS 'FK → model_versions (model_type = deck_encoder).';
COMMENT ON COLUMN deck_embeddings.embedding IS '128-dim pgvector.';

CREATE TABLE clusters (
  cluster_id   integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  model_id     integer        NOT NULL REFERENCES model_versions(model_id) ON DELETE CASCADE,
  target       cluster_target NOT NULL,
  label_index  integer        NOT NULL CHECK (label_index >= 0),
  name         text,
  description  text,
  size         integer        NOT NULL CHECK (size >= 0),
  centroid     vector(128),
  top_features jsonb          NOT NULL DEFAULT '{}',
  UNIQUE (model_id, label_index)
);
COMMENT ON TABLE  clusters IS 'Groups found by one clustering run: deck archetypes/sub-archetypes, or card roles and card packages.';
COMMENT ON COLUMN clusters.cluster_id   IS 'Surrogate key.';
COMMENT ON COLUMN clusters.model_id     IS 'FK → model_versions: the clustering run (algorithm + params) that produced it.';
COMMENT ON COLUMN clusters.target       IS 'deck or card.';
COMMENT ON COLUMN clusters.label_index  IS 'Label returned by the algorithm (noise, label -1, gets no row).';
COMMENT ON COLUMN clusters.name         IS 'Human label set by the team, e.g. "hand traps", "K9 variants". Role names are heuristics, never hard rules.';
COMMENT ON COLUMN clusters.description  IS 'What characterises the cluster.';
COMMENT ON COLUMN clusters.size         IS 'Number of members.';
COMMENT ON COLUMN clusters.centroid     IS 'Mean vector; used to assign a new deck quickly.';
COMMENT ON COLUMN clusters.top_features IS 'Most typical cards / words with inclusion rates, for explanations.';

CREATE TABLE deck_cluster_assignments (
  deck_id     bigint  NOT NULL REFERENCES decks(deck_id) ON DELETE CASCADE,
  model_id    integer NOT NULL REFERENCES model_versions(model_id) ON DELETE CASCADE,
  cluster_id  integer REFERENCES clusters(cluster_id) ON DELETE CASCADE,
  probability real    CHECK (probability BETWEEN 0 AND 1),
  map_x       real,
  map_y       real,
  PRIMARY KEY (deck_id, model_id)
);
COMMENT ON TABLE  deck_cluster_assignments IS 'Which cluster each deck fell into in each clustering run, plus its 2-D map position.';
COMMENT ON COLUMN deck_cluster_assignments.deck_id     IS 'FK → decks.';
COMMENT ON COLUMN deck_cluster_assignments.model_id    IS 'FK → model_versions (deck_clustering run).';
COMMENT ON COLUMN deck_cluster_assignments.cluster_id  IS 'FK → clusters; NULL = noise / outlier (HDBSCAN).';
COMMENT ON COLUMN deck_cluster_assignments.probability IS 'Membership strength (HDBSCAN / GMM).';
COMMENT ON COLUMN deck_cluster_assignments.map_x       IS 'UMAP 2-D x for the Meta Explorer map.';
COMMENT ON COLUMN deck_cluster_assignments.map_y       IS 'UMAP 2-D y.';

CREATE TABLE card_cluster_assignments (
  card_id     integer NOT NULL REFERENCES cards(card_id) ON DELETE CASCADE,
  model_id    integer NOT NULL REFERENCES model_versions(model_id) ON DELETE CASCADE,
  cluster_id  integer REFERENCES clusters(cluster_id) ON DELETE CASCADE,
  probability real    CHECK (probability BETWEEN 0 AND 1),
  map_x       real,
  map_y       real,
  PRIMARY KEY (card_id, model_id)
);
COMMENT ON TABLE  card_cluster_assignments IS 'Card role / package (engine) membership per clustering or community-detection run. Roles such as starter or hand trap are heuristic labels, not game rules.';
COMMENT ON COLUMN card_cluster_assignments.card_id     IS 'FK → cards.';
COMMENT ON COLUMN card_cluster_assignments.model_id    IS 'FK → model_versions (card_clustering or card_communities run).';
COMMENT ON COLUMN card_cluster_assignments.cluster_id  IS 'FK → clusters; NULL = unassigned.';
COMMENT ON COLUMN card_cluster_assignments.probability IS 'Membership strength.';
COMMENT ON COLUMN card_cluster_assignments.map_x       IS '2-D x for the card map.';
COMMENT ON COLUMN card_cluster_assignments.map_y       IS '2-D y.';

CREATE TABLE card_pair_stats (
  model_id       integer NOT NULL REFERENCES model_versions(model_id) ON DELETE CASCADE,
  card_a_id      integer NOT NULL REFERENCES cards(card_id) ON DELETE CASCADE,
  card_b_id      integer NOT NULL REFERENCES cards(card_id) ON DELETE CASCADE,
  decks_together integer NOT NULL CHECK (decks_together >= 0),
  support        real    NOT NULL,
  lift           real,
  npmi           real    CHECK (npmi BETWEEN -1 AND 1),
  jaccard        real    CHECK (jaccard BETWEEN 0 AND 1),
  PRIMARY KEY (model_id, card_a_id, card_b_id),
  CHECK (card_a_id < card_b_id)
);
COMMENT ON TABLE  card_pair_stats IS 'Co-occurrence statistics per card pair: the BASELINE model and one feature of the ranker. Only pairs above a support threshold are stored.';
COMMENT ON COLUMN card_pair_stats.model_id       IS 'FK → model_versions (model_type = cooccurrence_stats): the snapshot.';
COMMENT ON COLUMN card_pair_stats.card_a_id      IS 'FK → cards; always the smaller id so each pair is stored once.';
COMMENT ON COLUMN card_pair_stats.card_b_id      IS 'FK → cards; the larger id.';
COMMENT ON COLUMN card_pair_stats.decks_together IS 'Decks containing both cards.';
COMMENT ON COLUMN card_pair_stats.support        IS 'decks_together / all decks in the snapshot.';
COMMENT ON COLUMN card_pair_stats.lift           IS 'P(a,b) / (P(a)·P(b)).';
COMMENT ON COLUMN card_pair_stats.npmi           IS 'Normalised pointwise mutual information, -1 … 1.';
COMMENT ON COLUMN card_pair_stats.jaccard        IS '|decks with a and b| / |decks with a or b|.';

-- =====================================================================
-- D. RECOMMENDATIONS
-- =====================================================================
CREATE TABLE recommendation_runs (
  run_id              uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  deck_id             bigint      NOT NULL REFERENCES decks(deck_id) ON DELETE CASCADE,
  user_id             uuid        REFERENCES users(user_id) ON DELETE SET NULL,
  mode                rec_mode    NOT NULL,
  status              run_status  NOT NULL DEFAULT 'queued',
  request_params      jsonb       NOT NULL DEFAULT '{}',
  banlist_id          integer     REFERENCES banlists(banlist_id),
  embedding_model_id  integer     REFERENCES model_versions(model_id),
  ranker_model_id     integer     REFERENCES model_versions(model_id),
  clustering_model_id integer     REFERENCES model_versions(model_id),
  detected_cluster_id integer     REFERENCES clusters(cluster_id) ON DELETE SET NULL,
  latency_ms          integer     CHECK (latency_ms >= 0),
  error_message       text,
  created_at          timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  recommendation_runs IS 'One row per "Recommend" click: inputs, model versions used and outcome. Makes every result reproducible.';
COMMENT ON COLUMN recommendation_runs.run_id              IS 'UUID key.';
COMMENT ON COLUMN recommendation_runs.deck_id             IS 'FK → decks: the deck analysed.';
COMMENT ON COLUMN recommendation_runs.user_id             IS 'FK → users; NULL for a guest.';
COMMENT ON COLUMN recommendation_runs.mode                IS 'complete (fill empty slots) or improve (suggest swaps).';
COMMENT ON COLUMN recommendation_runs.status              IS 'queued / running / succeeded / failed.';
COMMENT ON COLUMN recommendation_runs.request_params      IS 'Snapshot of the request: {"k":10,"playstyle":"combo","budget":40,"owned_only":false}.';
COMMENT ON COLUMN recommendation_runs.banlist_id          IS 'FK → banlists: list applied by the legality filter.';
COMMENT ON COLUMN recommendation_runs.embedding_model_id  IS 'FK → model_versions: card embedding version used.';
COMMENT ON COLUMN recommendation_runs.ranker_model_id     IS 'FK → model_versions: ranker version used.';
COMMENT ON COLUMN recommendation_runs.clustering_model_id IS 'FK → model_versions: deck clustering version used.';
COMMENT ON COLUMN recommendation_runs.detected_cluster_id IS 'FK → clusters: archetype the deck was matched to.';
COMMENT ON COLUMN recommendation_runs.latency_ms          IS 'End-to-end compute time.';
COMMENT ON COLUMN recommendation_runs.error_message       IS 'Failure reason.';
COMMENT ON COLUMN recommendation_runs.created_at          IS 'Request time.';

CREATE TABLE recommendation_items (
  item_id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  run_id           uuid         NOT NULL REFERENCES recommendation_runs(run_id) ON DELETE CASCADE,
  rank             smallint     NOT NULL CHECK (rank >= 1),
  action           rec_action   NOT NULL,
  card_id          integer      NOT NULL REFERENCES cards(card_id),
  replaces_card_id integer      REFERENCES cards(card_id),
  section          deck_section NOT NULL,
  quantity         smallint     NOT NULL DEFAULT 1 CHECK (quantity BETWEEN 1 AND 3),
  score            real         NOT NULL,
  candidate_sources text[]      NOT NULL DEFAULT '{}',
  explanation      text         NOT NULL,
  evidence         jsonb        NOT NULL DEFAULT '{}',
  UNIQUE (run_id, rank),
  CHECK ((action = 'swap') = (replaces_card_id IS NOT NULL))
);
COMMENT ON TABLE  recommendation_items IS 'The ranked suggestions of a run, each with its explanation and the evidence behind it.';
COMMENT ON COLUMN recommendation_items.item_id           IS 'Surrogate key.';
COMMENT ON COLUMN recommendation_items.run_id            IS 'FK → recommendation_runs.';
COMMENT ON COLUMN recommendation_items.rank              IS 'Position in the list (1 = best).';
COMMENT ON COLUMN recommendation_items.action            IS 'add (fill a slot) or swap (replace a card).';
COMMENT ON COLUMN recommendation_items.card_id           IS 'FK → cards: card to add / swap in.';
COMMENT ON COLUMN recommendation_items.replaces_card_id  IS 'FK → cards: card to take out; required exactly when action = swap.';
COMMENT ON COLUMN recommendation_items.section           IS 'main, extra or side.';
COMMENT ON COLUMN recommendation_items.quantity          IS 'Copies suggested.';
COMMENT ON COLUMN recommendation_items.score             IS 'Ranker score.';
COMMENT ON COLUMN recommendation_items.candidate_sources IS 'Which generators proposed it: {embedding_ann, cluster_staple, role_gap, cooccurrence}.';
COMMENT ON COLUMN recommendation_items.explanation       IS 'Sentence shown to the user.';
COMMENT ON COLUMN recommendation_items.evidence          IS 'Numbers behind the sentence: cluster inclusion rate, top NPMI partner, role, SHAP values.';

CREATE TABLE recommendation_feedback (
  feedback_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  item_id     bigint           NOT NULL REFERENCES recommendation_items(item_id) ON DELETE CASCADE,
  user_id     uuid             NOT NULL REFERENCES users(user_id) ON DELETE CASCADE,
  verdict     feedback_verdict NOT NULL,
  comment     text,
  created_at  timestamptz      NOT NULL DEFAULT now(),
  UNIQUE (item_id, user_id)
);
COMMENT ON TABLE  recommendation_feedback IS 'Accept / reject clicks: online evaluation signal and future training labels.';
COMMENT ON COLUMN recommendation_feedback.feedback_id IS 'Surrogate key.';
COMMENT ON COLUMN recommendation_feedback.item_id     IS 'FK → recommendation_items.';
COMMENT ON COLUMN recommendation_feedback.user_id     IS 'FK → users.';
COMMENT ON COLUMN recommendation_feedback.verdict     IS 'accepted, rejected, saved_for_later.';
COMMENT ON COLUMN recommendation_feedback.comment     IS 'Optional reason typed by the user.';
COMMENT ON COLUMN recommendation_feedback.created_at  IS 'Click time.';

-- =====================================================================
-- Indexes (beyond PK / UNIQUE)
-- =====================================================================
CREATE INDEX cards_name_trgm_idx      ON cards USING gin (name gin_trgm_ops);
CREATE INDEX cards_search_idx         ON cards USING gin (search_tsv);
CREATE INDEX cards_archetype_idx      ON cards (archetype_id);
CREATE INDEX deck_cards_card_idx      ON deck_cards (card_id);
CREATE INDEX decks_tournament_idx     ON decks (tournament_id);
CREATE INDEX decks_owner_idx          ON decks (owner_user_id) WHERE owner_user_id IS NOT NULL;
CREATE INDEX decks_event_date_idx     ON decks (format, event_date);
CREATE INDEX decks_near_dup_idx       ON decks (near_duplicate_group) WHERE near_duplicate_group IS NOT NULL;
CREATE INDEX banlist_entries_card_idx ON banlist_entries (card_id);
CREATE INDEX card_prices_card_idx     ON card_prices (card_id, captured_on DESC);
CREATE INDEX rec_runs_deck_idx        ON recommendation_runs (deck_id, created_at DESC);
CREATE INDEX rec_items_run_idx        ON recommendation_items (run_id);
CREATE INDEX dca_cluster_idx          ON deck_cluster_assignments (cluster_id);
CREATE INDEX cca_cluster_idx          ON card_cluster_assignments (cluster_id);
CREATE INDEX dq_open_idx              ON data_quality_issues (issue_type) WHERE resolved_at IS NULL;
-- Vector (ANN) indexes  -  pgvector HNSW, cosine distance
CREATE INDEX card_emb_hnsw      ON card_embeddings      USING hnsw (embedding vector_cosine_ops);
CREATE INDEX card_text_emb_hnsw ON card_text_embeddings USING hnsw (embedding vector_cosine_ops);
CREATE INDEX deck_emb_hnsw      ON deck_embeddings      USING hnsw (embedding vector_cosine_ops);

-- =====================================================================
-- Views
-- =====================================================================
-- Section sizes per deck
CREATE VIEW v_deck_summary AS
SELECT d.deck_id,
       COALESCE(SUM(dc.quantity) FILTER (WHERE dc.section = 'main'),  0) AS main_count,
       COALESCE(SUM(dc.quantity) FILTER (WHERE dc.section = 'extra'), 0) AS extra_count,
       COALESCE(SUM(dc.quantity) FILTER (WHERE dc.section = 'side'),  0) AS side_count
FROM decks d
LEFT JOIN deck_cards dc ON dc.deck_id = d.deck_id
GROUP BY d.deck_id;

-- Basic legality: sizes, copies across sections, ban-list limits, extra-deck placement.
-- is_legal = a finished deck; is_valid_partial = an unfinished deck the engine may complete.
CREATE VIEW v_deck_legality AS
WITH copies AS (
  SELECT dc.deck_id, dc.card_id, SUM(dc.quantity) AS total_copies,
         BOOL_OR(dc.section = 'extra') AS in_extra, BOOL_OR(dc.section = 'main') AS in_main
  FROM deck_cards dc GROUP BY dc.deck_id, dc.card_id
), violations AS (
  SELECT c.deck_id,
         COUNT(*) FILTER (WHERE c.total_copies > COALESCE(be.max_copies, 3)) AS copy_violations,
         COUNT(*) FILTER (WHERE (c.in_extra AND NOT k.is_extra_deck)
                             OR (c.in_main  AND k.is_extra_deck))          AS section_violations
  FROM copies c
  JOIN decks d  ON d.deck_id = c.deck_id
  JOIN cards k  ON k.card_id = c.card_id
  LEFT JOIN banlist_entries be ON be.banlist_id = d.banlist_id AND be.card_id = c.card_id
  GROUP BY c.deck_id
)
SELECT s.deck_id, s.main_count, s.extra_count, s.side_count,
       COALESCE(v.copy_violations, 0)    AS copy_violations,
       COALESCE(v.section_violations, 0) AS section_violations,
       (s.main_count BETWEEN 40 AND 60 AND s.extra_count <= 15 AND s.side_count <= 15
        AND COALESCE(v.copy_violations, 0) = 0 AND COALESCE(v.section_violations, 0) = 0) AS is_legal,
       (s.main_count <= 60 AND s.extra_count <= 15 AND s.side_count <= 15
        AND COALESCE(v.copy_violations, 0) = 0 AND COALESCE(v.section_violations, 0) = 0) AS is_valid_partial
FROM v_deck_summary s
LEFT JOIN violations v ON v.deck_id = s.deck_id;

-- Card popularity per ban-list period (refreshed after each ingestion)
CREATE MATERIALIZED VIEW mv_card_meta_stats AS
WITH period_decks AS (
  SELECT d.deck_id, d.banlist_id, d.placement_rank
  FROM decks d WHERE d.origin = 'tournament' AND d.banlist_id IS NOT NULL
), totals AS (
  SELECT banlist_id, COUNT(*) AS decks_total FROM period_decks GROUP BY banlist_id
)
SELECT pd.banlist_id, dc.card_id,
       COUNT(DISTINCT pd.deck_id)                                   AS decks_with_card,
       t.decks_total,
       COUNT(DISTINCT pd.deck_id)::real / t.decks_total            AS inclusion_rate,
       AVG(dc.quantity)::real                                       AS avg_copies,
       COUNT(DISTINCT pd.deck_id) FILTER (WHERE pd.placement_rank <= 8) AS top8_decks_with_card
FROM period_decks pd
JOIN deck_cards dc ON dc.deck_id = pd.deck_id AND dc.section = 'main'
JOIN totals t      ON t.banlist_id = pd.banlist_id
GROUP BY pd.banlist_id, dc.card_id, t.decks_total;
CREATE UNIQUE INDEX mv_card_meta_stats_uq ON mv_card_meta_stats (banlist_id, card_id);

-- =====================================================================
-- Seed data: data sources identified in the data research (Nov 2026).
-- All start as pending_review and inactive until their terms of use are checked.
-- =====================================================================
INSERT INTO data_sources (name, kind, base_url, provides, terms_notes) VALUES
 ('YGOPRODeck API v7', 'api', 'https://db.ygoprodeck.com/api/v7/', '{cards,banlists}',
  'Main card catalog. Max 20 requests/s; store data locally; download images once, never hotlink.'),
 ('Hugging Face yugioh-decks', 'file_import', 'https://huggingface.co/datasets/feregrino/yugioh-decks', '{decks}',
  'Initial deck corpus after quality and licence checks; loaded as origin = community (results not verified).'),
 ('Konami YCS decklists', 'manual', 'https://yugiohblog.konami.com/', '{decks,tournaments}',
  'Official top-cut decklists; reliable verified competitive sample (results_verified = true).'),
 ('YGOPRODeck tournament archive', 'scrape', 'https://ygoprodeck.com/tournaments/', '{decks,tournaments}',
  'Tournament archive, decklists and event details; competitive context and trends.'),
 ('YGOResources API', 'api', 'https://db.ygoresources.com/about/api', '{cards,rulings}',
  'Supplementary card data and rulings; cross-checking and special cases.'),
 ('Konami Forbidden & Limited List', 'manual', 'https://www.yugioh-card.com/en/limited/', '{banlists}',
  'Official ban list by format and effective date.');

-- =====================================================================
-- Database roles (least privilege). Passwords are set outside this script.
-- =====================================================================
CREATE ROLE read_only  NOLOGIN;
CREATE ROLE app_rw     NOLOGIN;
CREATE ROLE etl_writer NOLOGIN;
CREATE ROLE ml_writer  NOLOGIN;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO read_only, app_rw, etl_writer, ml_writer;
GRANT INSERT, UPDATE, DELETE ON users, user_preferences, user_collection, user_card_rules,
      decks, deck_cards, recommendation_runs, recommendation_items, recommendation_feedback TO app_rw;
GRANT INSERT, UPDATE, DELETE ON data_sources, ingestion_runs, raw_payloads, data_quality_issues,
      archetypes, cards, card_images, card_sets, card_printings, card_prices, banlists, banlist_entries,
      tournaments, decks, deck_cards TO etl_writer;
GRANT INSERT, UPDATE, DELETE ON model_versions, card_embeddings, card_text_embeddings, deck_embeddings,
      clusters, deck_cluster_assignments, card_cluster_assignments, card_pair_stats TO ml_writer;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO app_rw, etl_writer, ml_writer;
-- Login users inherit one role each, e.g.:  CREATE ROLE deckmind_api LOGIN IN ROLE app_rw;
