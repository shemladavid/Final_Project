# Database handover and banlist import specification
Reviewed the actual DeckMind_schema.sql in the supplied project archive. PostgreSQL `banlists` has generated `banlist_id`, `format` (game_format enum, use `tcg`), `effective_date`, `source_url`, `notes`, unique(format,effective_date). `banlist_entries` has composite primary key (banlist_id,card_id), foreign keys to banlists and cards, status enum `forbidden`, `limited`, `semi_limited`; `max_copies` is generated as 0/1/2. `cards.card_id` is integer primary key; `konami_id` is a separate unique field and `name` is unique. Do not confuse IDs.

## Import contract (future CSV files)
- banlists.csv: format,effective_date,source_url,notes
- banlist_entries.csv: format,effective_date,card_id,status
- Use full restricted-card snapshots; unlimited cards are omitted, not inserted as an unsupported enum. Never infer unlimited from an incomplete snapshot.

## Safe loading sequence
1. Obtain complete official lists and clearance for storage; preserve provenance and raw snapshots privately.
2. Resolve names to canonical cards using exact matching first and manually review unmatched or ambiguous variants. Reject placeholder cards. Verify regional release dates.
3. Stage both CSVs in temporary tables, verify dates, enums, non-null keys, no duplicate rows, all card IDs exist, all entries match a snapshot, and reconcile status counts with the official lists. Record expected counts separately from actual counts.
4. In one transaction, insert snapshots by (format,effective_date), resolve generated IDs, insert entries, compare the complete staged and database sets. Abort on conflicts or differences; never silently overwrite a historical list. Do not insert max_copies. Commit only after review.
5. For a tournament select the latest complete TCG snapshot with effective_date <= event_date. If none exists, reject rather than assume unrestricted play. Sum copies across sections; enforce 0/1/2 or default 3 only for verified complete snapshots.
6. Test a forbidden card, limited card across sections, semi-limited card, unlimited card, missing snapshot, delayed effective date and duplicate import. Record results and ingestion run with Ziv's loader.

No live database connection, complete card export or loader was available; this is a schema-aligned specification, not a tested migration. No database modifications were made.
