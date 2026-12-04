# data/

Local working area for datasets, kept out of git (see `.gitignore` in this
folder). Not used yet — the ETL pipeline currently reads sources directly
and writes straight into PostgreSQL rather than staging files here.

- `raw/` — source payloads as fetched, before cleaning
- `processed/` — cleaned/normalized exports
- `samples/` — small files safe to eyeball or share (e.g. a few decks)
- `exports/` — data handed between team members (e.g. `etl/loaders/export_decks.py` output)

Anything meant to persist across machines should go through DVC (planned,
not yet set up — see `docs/project_management/work_plan.md`) or the shared
database, not a committed file in here.
