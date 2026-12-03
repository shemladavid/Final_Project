# DeckMind AI – data import kit

Gets real data into the DeckMind database: the full card catalog from the YGOPRODeck API, ban lists, and decks from any source in one shared CSV format (or `.ydk` files). Everything is logged in `ingestion_runs`, `raw_payloads` and `data_quality_issues`, and every loaded deck is checked against the deck rules (`v_deck_legality`).

```
deckmind-etl/
├─ docker-compose.yml        PostgreSQL 16 + pgvector; applies the schema on first start
├─ db/init/01_schema.sql     = DeckMind_schema.sql (v0.2)
├─ requirements.txt
├─ etl/
│  ├─ load_cards.py          card catalog from YGOPRODeck (cards, archetypes, artworks, sets, printings, prices)
│  ├─ load_banlists.py       ban-list history CSV (David)
│  ├─ load_decks.py          decks from the team CSV format or a folder of .ydk files
│  ├─ export_decks.py        decks (and cards) back out as CSV for Reut
│  └─ common.py
└─ templates/
   ├─ decks_template.csv     the deck-file format everyone uses
   └─ banlist_template.csv
```

## 1. One-time setup (Windows, PowerShell)

Needs Docker Desktop and Python 3.12.

```powershell
cd deckmind-etl
docker compose up -d                 # first start creates the database and all 30 tables
python -m venv .venv
.venv\Scripts\Activate.ps1
pip install -r requirements.txt
```

The scripts connect to `postgresql://deckmind:deckmind@localhost:5432/deckmind`. To use another database, set `$env:DATABASE_URL = "postgresql://user:pass@host:5432/db"` first.
If port 5432 is taken by a local PostgreSQL, change the left side of `"5432:5432"` (e.g. `"5433:5432"`) and set `DATABASE_URL` to match.

## 2. Approve the sources you will load

The loaders refuse any source whose terms have not been reviewed. After David's review, approve each source once (any SQL client, or `docker exec -it deckmind-db psql -U deckmind`):

```sql
UPDATE data_sources
SET terms_status = 'approved', terms_reviewed_on = CURRENT_DATE, is_active = true,
    terms_notes = 'Reviewed by David: <what the terms allow>'
WHERE name = 'YGOPRODeck API v7';
```

A source not in the list yet:

```sql
INSERT INTO data_sources (name, kind, base_url, provides, terms_status, terms_reviewed_on, terms_notes, is_active)
VALUES ('Yu-Gi-Oh! Meta', 'scrape', 'https://yugiohmeta.com/', '{decks,tournaments}',
        'approved', CURRENT_DATE, '<what the owners allowed>', true);
```

`--allow-pending` skips this check, for local tests only.

## 3. Load, in this order

```powershell
# a) Card catalog: one API call (plus one for set details). Run again any time; it skips if nothing changed.
python etl/load_cards.py --banlist-snapshot

# b) Ban-list history from David (format,effective_date,card_id,card_name,status)
python etl/load_banlists.py banlists.csv --source "Konami Forbidden & Limited List"

# c) Decks: one CSV per source
python etl/load_decks.py ycs_decks.csv --source "Konami YCS decklists" --origin tournament --verified
python etl/load_decks.py --ydk path\to\ydk_folder --source "Hugging Face yugioh-decks" --origin community

# d) Hand the data to Reut
python etl/export_decks.py decks_export.csv --cards cards_export.csv
```

`--banlist-snapshot` stores today's TCG status from the API as a ban list dated today. It applies to decks dated today or later, so it covers user decks; past events need David's dated history.

Load order matters only once: cards before ban lists and decks. Every script is safe to rerun:
- cards are updated in place;
- a deck with the same source and `deck_key` is replaced if its list changed and skipped if it did not;
- a ban list for the same format and date is replaced.

## 4. The deck CSV (send this to David)

One row per card line; `templates/decks_template.csv` has an example.

| column | required | notes |
| --- | --- | --- |
| deck_key | yes | stable id of the deck inside its source; reruns use it |
| deck_name | | defaults to deck_key |
| event_name, event_date | | same name + date = one tournament; the date (YYYY-MM-DD) picks the ban list and drives the time split |
| event_tier | | world_championship, wcq_national, wcq_regional, ycs, regional, locals, online, other |
| placement, placement_rank | | "Top 8" and 8 |
| archetype_label | | as the source names it |
| format | | tcg (default), ocg, goat, master_duel, genesys |
| section | yes | main, extra, side |
| card_id / card_name | one of them | passcode, or English name |
| quantity | yes | 1–3 (repeated lines for the same card are added up) |
| deck_url | | where the list came from |

What the loader does with problems:

| Situation | Result |
| --- | --- |
| Alternate-artwork passcode | Resolved to the original card silently |
| Card name with a typo | Fuzzy-matched (score ≥ 92), loaded, logged as `ambiguous_card_name` (info) |
| Card not found at all | Deck skipped, `unknown_card` (error); `--keep-partial` loads it without that card |
| More than 3 copies of a card in a section | Deck skipped, `invalid_copy_count` |
| Same list twice in one event | Second one skipped, `duplicate_deck` |
| "???" placeholder card | Loaded, flagged `placeholder_card` (excluded from training) |
| No ban list on or before the event date | Loaded, `banlist_conflict` warning; copies checked against 3 |
| Event without a date | Deck loaded without a tournament, `missing_field` warning |

Decks that load but break a rule (too many copies of a Limited card, an Extra Deck monster in the Main Deck) stay in the database and show up in `v_deck_legality`.

## 5. Useful checks

```sql
-- what has been loaded
SELECT s.name, d.origin, d.results_verified, count(*) AS decks, min(d.event_date), max(d.event_date)
FROM decks d JOIN data_sources s USING (source_id) GROUP BY 1, 2, 3;

-- legality of everything loaded
SELECT is_legal, is_valid_partial, count(*) FROM v_deck_legality GROUP BY 1, 2;

-- open data-quality issues
SELECT issue_type, severity, count(*) FROM data_quality_issues WHERE resolved_at IS NULL GROUP BY 1, 2 ORDER BY 3 DESC;

-- most played cards (after REFRESH MATERIALIZED VIEW mv_card_meta_stats)
SELECT c.name, m.inclusion_rate FROM mv_card_meta_stats m JOIN cards c USING (card_id)
ORDER BY m.inclusion_rate DESC LIMIT 20;
```

Not in this kit yet (after the meeting): downloading card images to object storage, near-duplicate grouping inside the database (Reut handles it in Python for now), and Alembic migrations.
