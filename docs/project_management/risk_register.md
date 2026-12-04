# Risk Register

Migrated from the "Design decisions and main risks" table in
`docs/architecture/DeckMind_AI_Architecture.md` (planning draft, 4 Nov 2026).
Impact × likelihood scoring, an owner, and a trigger per risk are still
missing — see `docs/project_management/work_plan.md`, Ziv's §9 task.

| Risk | Effect | Mitigation in the design | Impact × likelihood | Owner | Trigger | Plan B |
| --- | --- | --- | --- | --- | --- | --- |
| Too few usable decklists, or terms that forbid training | Weak training data; no DAE | Six candidate sources, each gated by a terms review (`data_sources.terms_status`); verified results kept apart from community lists; start from baselines that need less data | TBD | TBD | TBD | TBD |
| Card identity mismatches | Wrong or lost cards in decks | Alternate-art ids resolved through `card_images`; fuzzy name matching; "???" placeholder cards flagged; issues logged | TBD | TBD | TBD | TBD |
| Meta drift and data leakage | Inflated offline scores | Ban list stored on every deck; time-based train/test split; near-identical decks grouped on one side | TBD | TBD | TBD | TBD |
| New cards with no history | Never recommended | Card-text embeddings as a cold-start signal | TBD | TBD | TBD | TBD |
| Slow responses | Poor demo | Precomputed vectors with HNSW indexes; cache by deck content hash | TBD | TBD | TBD | TBD |
| Advanced models overfit or take too long | Late or weak ML pillar | DAE only after baselines exist; LightGCN kept as a stretch goal | TBD | TBD | TBD | TBD |
| No real users for evaluation | Hard to prove value | Hidden-card evaluation on held-out decks plus a small user test | TBD | TBD | TBD | TBD |
