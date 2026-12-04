
# DeckMind AI – Interim Report Work Plans

Nov 30, 2026 · @זיו קורולקר

## Overview

The interim report is due Jan 14, 2027; each of us owns about 60 hours of work and roughly a third of the 10–20 page main body, with a full team draft by Dec 27, 2026 and a content freeze on Jan 10, 2027.

Roles follow the three-person split in `Final_Project_Guidelines_2026` (slide 14), matched to what each of us already does on DeckMind AI. Roles are not silos: everyone reviews the whole report and must be able to explain every section at the review.

| Member | Guideline role | Owns in the report (main body) | Est. pages | Est. effort |
| --- | --- | --- | --- | --- |
| Reut | Student A – Algorithm / Analytics | §2 literature (ML papers), §3 technical metrics, §5 model selection, §6 evaluation plan, §7 explainability | \~6 | \~62 h |
| David | Student B – Database & Data Collection | §2 existing YGO tools, §3 use case + KPIs, §4 data (all), §7 fairness + privacy, data appendices | \~6 | \~60 h |
| Ziv | Student C – Coordination, Integration & Reports | §1 executive summary, §5 architecture + design decisions + resources, §8 engineering, §9 Gantt + risks, report editing, thin web slice | \~5 + editing | \~60 h |

Why this split is even: Reut carries the hardest technical work (new experiments) but writes fewer standalone pages; David carries the largest data workload (new collection, EDA v2); Ziv carries the integration code, the architecture chapter and all editing, which is spread across every week.

Shared checkpoints (30-minute calls):

1. Mon 30 Nov – kickoff: agree this plan, outline, page budget, file naming.
2. Sun 6 Dec – data decision locked (sources, date range, training-use question answered).
3. Sun 13 Dec – new dataset in the database; first rerun of baselines.
4. Sun 20 Dec – section drafts v0 shared; results numbers frozen for writing.
5. Sun 27 Dec – full draft v1 assembled.
6. Sun 3 Jan – peer review done; advisor meeting the same week.
7. Sun 10 Jan – content freeze; 11–13 Jan formatting and PDF; submit 13 Jan (one day buffer).

## Gap assessment

We have solid raw material for §4 and §5 but almost nothing written for §6–§9, no numerical target in §3, and our only deck data is an undated \~2017 community sample that is too small (206 legal decks vs. our own 300–1,000 target).

What exists today: a PostgreSQL database (30 tables, 14,683 cards, 245 imported decks, 9,904 deck-card rows), a quality funnel (324 → 261 → 255 → 245 → 206 legal), first EDA charts, a popularity vs. co-occurrence baseline (+64% with co-occurrence, still \~78% of hidden cards missed), a Hebrew research summary with 7 references, and English architecture, stack and database design docs.

| Report section | What we already have | What is missing | Owner |
| --- | --- | --- | --- |
| 1. Executive summary | Problem framing in the architecture doc; baseline numbers | The text itself; a "current status" paragraph with real numbers | Ziv |
| 2. Literature review | 7 references in the clustering research (Hebrew, one line each); YGO tools survey | Per-paper method + reported results; a gap statement; theoretical justification for DAE, Item2Vec, HDBSCAN | Reut (ML papers), David (YGO / CCG tools) |
| 3. Problem & metrics | Recall@K used; NDCG@K and legality share planned; user flows in the architecture doc | End-to-end use case narrative; KPIs; formal metric definitions; a numerical target justified by baseline or literature | David (use case, KPIs), Reut (technical metrics) |
| 4. Data & EDA | HF sample, card catalog, QC funnel, card-frequency and deck-size charts | Copyright / terms status per source; recent dated tournament decks with ban list; missing-value table, outliers, correlations; how staple-card bias and imbalance are handled | David |
| 5. Architecture | Architecture diagram, stack, design-decision table, schema | Diagram updated to the real pipeline; model alternatives described; trade-off tables (DAE vs. alternatives, SQL vs. NoSQL); hardware, cost, run times, latency | Ziv (system), Reut (models) |
| 6. Evaluation plan | Jaccard ≥ 0.70 grouping, 80/20 split, 20% masking | Validation split; time-based split; naive baseline formally defined; error-analysis plan; significance tests | Reut |
| 7. Ethics & explainability | Explanation idea (cluster / engine); SHAP in the stack | Model-level vs. prediction-level explanations; fairness (meta / popularity bias, budget players); privacy, GDPR, licensing | Reut (explainability), David (fairness, privacy) |
| 8. Engineering | Git planned; Docker Compose for PostgreSQL | Repo structure confirmed; data versioning (DVC); planned README; tests | Ziv |
| 9. Project & risks | Risk table in the architecture doc | Gantt to final submission; Plan B per risk | Ziv |
| Midterm checklist (guidelines slide 22) | Database pillar shown at the November meeting | Visible progress on the web pillar; response to advisor feedback; evidence of reproducibility and tests | Ziv (web, feedback log), all |

The last row is not in the interim PDF, but the guidelines' midterm checklist requires visible progress on all three pillars, so a thin working web slice is included in Ziv's plan.

## Work plan – Reut (Student A, Algorithm / Analytics)

Reut turns the one-off baseline notebook into a repeatable evaluation harness, sets the numerical target, adds one learned model (Item2Vec + clustering), and writes the methodology chapters – about 62 hours and 6 pages.

### What is missing in this area

- The baseline runs once, in a notebook, with an 80/20 split and no validation set or repeated seeds, so we cannot report variance or significance.
- No formal metric definitions and no numerical target (§3 requires both, with a justification).
- No learned model yet: the guidelines rate pure co-occurrence as low difficulty, and the report must show at least one learned method beyond it.
- The literature is a list of titles; §2 needs what each paper did and what it achieved.
- No written evaluation protocol, error-analysis plan, significance tests or explainability design (§6, §7).

### Step-by-step plan

**Phase 1 – set up (30 Nov – 6 Dec, \~12 h)**

1. By 2 Dec, send David data requirements v2: required fields (deck\_id, section, card\_id, quantity, event\_date, format, source), date range (2025–2026 TCG), minimum size (300 legal decks, ideal 1,000), and which ban list each deck must map to.
2. Move the baseline code from the notebook into the repo as an evaluation module: masking, Recall@K, NDCG@K, legality share, a fixed seed, results saved per deck as CSV.
3. Add a validation split (train / val / test = 70 / 15 / 15 by Jaccard group) and run every model over 5 seeds.
4. Read the 7 papers already cited plus 2–3 more, and fill one extraction table per paper: task, data size, method, metric, reported result. Take numbers only from the papers themselves.

**Phase 2 – metrics and target (7 – 13 Dec, \~12 h)**

1. Write formal definitions (LaTeX) for Recall@K, NDCG@K, legal-recommendation rate, catalog coverage and a popularity-bias measure (mean popularity of recommended cards).
2. Rerun popularity and co-occurrence baselines on the current 206 decks across 5 seeds: report mean and 95% CI at K = 10, 20.
3. Set the target: the primary model must beat co-occurrence Recall@20 by a relative margin larger than the baseline's seed-to-seed spread, sized by the gains the literature reports; legality 100% after the rule filter. Write the 1-paragraph justification.
4. Define the naive baselines formally: global popularity, co-occurrence, and an "archetype popularity" heuristic where tags exist.

**Phase 3 – experiments on the new data (14 – 20 Dec, \~16 h)**

1. When David delivers the dated dataset (13 Dec), switch to a time-based split (train on older events, test on newest) and rerun all baselines.
2. Train Item2Vec (gensim) on decks; recommend by nearest neighbours of the partial deck. Compare to the baselines with the harness.
3. Run UMAP + HDBSCAN on deck vectors: number of clusters, noise share, DBCV or silhouette, and one 2-D cluster figure.
4. Record training and inference times and the machine used; send them to Ziv for §5 Resources.
5. Stretch only: a first small denoising autoencoder run, labelled preliminary. Skip it if Phase 3 runs late.
6. Freeze the results table on 20 Dec and send it, with the figures, to Ziv.

**Phase 4 – write (21 – 27 Dec, \~16 h)**

1. §2 ML part (\~2 pages): state of the art per paper, the gap (no learned, full-deck-context recommender for Yu-Gi-Oh!), and why DAE + embeddings should capture multi-card synergies that pair counts miss.
2. §3 technical metrics (\~1 page): formulas, the target and its justification.
3. §5 model selection (\~1 page): baselines and primary model, plus a trade-off table (co-occurrence, Item2Vec, DAE, LightGCN) on accuracy, data needed, training cost and explainability.
4. §6 evaluation plan (\~1.5 pages): split and leakage controls (Jaccard grouping, time split, no deck in two splits); baselines; error analysis by cluster, card type (Main vs. Extra, staple vs. archetype card), deck popularity and new cards; significance via paired per-deck Wilcoxon signed-rank test and paired bootstrap 95% CI, Holm correction across K values.
5. §7 explainability (\~0.5 page): model level (card-embedding neighbours, cluster profiles) vs. prediction level (which cards in the user's deck drove each suggestion, and its cluster).

**Phase 5 – review (28 Dec – 10 Jan, \~6 h)**

1. Review David's §4 for consistency with the split and metrics; review Ziv's §1 and §5 numbers.
2. Address comments from the team review and the advisor meeting.

### Deliverables

- [ ] Data requirements v2 to David – 2 Dec
- [ ] Evaluation module in the repo, 5-seed baseline results – 13 Dec
- [ ] Literature extraction table (9–10 papers) – 13 Dec
- [ ] Results table + Item2Vec and clustering figures + run times – 20 Dec
- [ ] Draft §2 (ML), §3 (technical), §5 (models), §6, §7 (explainability) – 27 Dec
- [ ] Final revisions – 10 Jan

### Dependencies

- Needs from David: dated tournament decks loaded in the database by 13 Dec; ban-list entries per date for the legality metric. Until then, all work runs on the HF sample.
- Needs from Ziv: repo layout and DVC set up by 6 Dec; report template by 2 Dec; the advisor's answer on training with the community corpus by 6 Dec.
- Gives to Ziv: results table, figures and run times on 20 Dec (feeds §1, §5, the web slice's model output).
- Plan B: if the new dataset has fewer than 300 decks, report on the HF sample with a grouped split and state the limitation; if Item2Vec does not beat co-occurrence, report it honestly and position the DAE as the next step.

## Work plan – David (Student B, Database & Data Collection)

David secures a recent, dated, legally usable deck dataset, takes ownership of the data layer, produces EDA v2, and writes the data chapter plus the use case, KPIs and privacy parts – about 60 hours and 6 pages.

### What is missing in this area

- Our only deck data is the HF community sample: no event dates, a \~2017 meta, 206 legal decks. It cannot support a time-based split or a ban-list legality check.
- No documented terms-of-use status for any source; §4 asks for copyright considerations explicitly.
- Ban lists are a single snapshot (19 Nov 2026, 253 limited cards); history per event date is missing.
- EDA covers frequency and deck size only: no missing-value table, outlier review, correlations or imbalance analysis.
- No written answer to "how did you handle imbalance, noise and bias" (staple-card bias is visible in the charts but not addressed).
- No use-case narrative, KPIs, fairness or privacy text.
- No ERD or data dictionary in report form (the guidelines list both as database deliverables).

### Step-by-step plan

**Phase 1 – sources and ownership (30 Nov – 6 Dec, \~14 h)**

1. Review terms for every candidate source (HF yugioh-decks, YGOPRODeck API and tournament archive, Konami YCS decklists, YGOResources). One row each: access method, licence / terms, allowed use (explore, train, display), open questions. Email the owner where terms are unclear.
2. Choose the 2025–2026 TCG source and the exact date range (for example, from one ban-list change to the latest event). Target at least 300 legal decks.
3. Find a source for historical ban lists covering that range and load them into `banlists` and `banlist_entries`.
4. One-hour handover with Ziv: the loader, the import checks, how to rerun the pipeline. From then on David owns the data layer.
5. Bring the terms table to the 6 Dec checkpoint so the team and advisor can lock the data decision.

**Phase 2 – collect and load (7 – 13 Dec, \~18 h)**

1. Collect the decks (API or YDK files; scraping only where the terms allow it). Save raw payloads so cleaning can be rerun.
2. Load through the existing loader with `tournaments.event_date`, placement and the ban list in force; fill `data_sources` and `ingestion_runs`.
3. Run checks: card-id mapping (alt art, unknown ids), section sizes, copies against the ban list at the event date, near-duplicate decks. Log every failure to `data_quality_issues`.
4. Remove or pseudonymise player names at import.
5. Export the dataset with a one-page data card (counts, date range, rejected decks and why) and hand it to Reut on 13 Dec.

**Phase 3 – EDA v2 and data documentation (14 – 20 Dec, \~14 h)**

1. Build one EDA notebook in the repo covering both datasets: quality funnel per source, missing values per field, deck-size distribution, card-frequency long tail (share of slots taken by staples), archetype distribution (imbalance), decks per month, outliers, and a co-occurrence heatmap of the top 30 cards.
2. Add one comparison figure: 2017 community meta vs. 2025–2026 tournament meta (top cards and archetypes). This is our evidence for meta drift.
3. Write the data-challenges answers with Reut: staple bias (popularity-bias metric, down-weighting staples), archetype imbalance (per-cluster reporting), noise (id mapping, placeholder cards), bias (tournament winners over-represented; TCG only).
4. Produce the ERD for the core tables and a data dictionary (column, type, meaning, constraint, source) for cards, decks, deck\_cards, tournaments, banlists, banlist\_entries and data\_sources. Send to Ziv by 20 Dec for the appendix.

**Phase 4 – write (21 – 27 Dec, \~10 h)**

1. §2 existing tools (\~0.5 page): YGOPRODeck, NEURON, YGOlytics, YGO.info, EDHREC – what each recommends and why none uses full-deck context.
2. §3 use case and KPIs (\~1 page): the end-to-end player flow (import a partial deck → legal suggestions → explanation → accept or reject). KPIs with a way to measure each: suggestion acceptance rate (from `recommendation_feedback`), share of completed decks that are legal, time to complete a deck, and satisfaction in a small player test.
3. §4 data (\~3.5 pages): sources and terms, collection, EDA, pipeline, challenges.
4. §7 fairness and privacy (\~0.8 page): popularity bias against budget and rogue decks; meta and format bias; personal data kept to email and an Argon2 password hash; GDPR consent, deletion and minimisation; Konami IP in card text and images, used for non-commercial study.

**Phase 5 – review (28 Dec – 10 Jan, \~4 h)**

1. Review Reut's §6 (the split must match the data) and Ziv's §5 architecture diagram (the data flow must match the real pipeline).
2. Address comments.

### Deliverables

- [ ] Source and terms table – 6 Dec
- [ ] Historical ban lists loaded – 10 Dec
- [ ] Dated tournament dataset in the database + data card – 13 Dec
- [ ] EDA v2 notebook and figures – 20 Dec
- [ ] ERD + data dictionary – 20 Dec
- [ ] Draft §2 (tools), §3 (use case, KPIs), §4, §7 (fairness, privacy) – 27 Dec
- [ ] Final revisions – 10 Jan

### Dependencies

- Needs from Reut: data requirements v2 by 2 Dec.
- Needs from Ziv: the database handover by 3 Dec; DVC ready for data snapshots by 6 Dec; the advisor's answer on training with the community corpus by 6 Dec.
- Gives to Reut: the dated dataset and ban lists on 13 Dec (blocks Phase 3 of her plan).
- Gives to Ziv: terms table (6 Dec), ERD, data dictionary and EDA figures (20 Dec).
- Plan B: if no source with clear terms gives 300 dated decks by 10 Dec, collect about 100 recent top decks by hand from public decklists as a test-only set, train on the HF sample, and state this in §4 and §9.

## Work plan – Ziv (Student C, Coordination, Integration & Reports)

Ziv runs the schedule and advisor contact, sets up the engineering base, builds a thin working web-to-model slice, writes the system chapters, and assembles and edits the full report – about 60 hours and 5 pages plus editing.

### What is missing in this area

- No report template, page budget or writing conventions, and no single place where drafts come together.
- The web pillar has nothing to show; the midterm checklist asks for visible progress on all three pillars.
- No record of advisor feedback and our responses (the checklist asks for a "clear response to feedback"), and the open question on training with the community corpus is unanswered.
- Data versioning (DVC), CI and tests are not set up; the README structure is not written.
- The architecture diagram shows the target system, not what actually runs; there are no trade-off tables in report form and no hardware, cost or latency figures.
- No Gantt to final submission and no Plan B per risk.

### Step-by-step plan

**Phase 1 – coordinate and set up (30 Nov – 6 Dec, \~14 h)**

1. 30 Nov kickoff: agree this plan. By 2 Dec, share the report template: §1–§9 headings with owners and page budgets, appendices list, figure and citation style (APA, as in the research summary), English throughout. **[Done — `Interim_Report_Template.md` committed 3 Dec with §1–§9 headings and owners, page budgets, an APA/English conventions note, and appendices A–E; the kickoff meeting itself is not verifiable from the repo.]**
2. Email the advisor the open questions (training with the community corpus; time split; KPIs expected) and book two meetings: one in the week of 6 Dec, one around 4–6 Jan with draft v1. **[Not verifiable from the repo — no email, calendar entry, or meeting note exists in the repository; cannot confirm or deny this happened.]**
3. Start a feedback log: date, feedback, our action, where it is answered in the report. **[Not started — no feedback-log file exists anywhere in the repository.]**
4. Repo: confirm the layout from the architecture doc (backend, ml, etl, web, db, docs), PR + one review on main, `.env.example` with no secrets, DVC with a shared remote for data exports and raw payloads. **[Partial — the repo now has `backend/`, `ml/`, `etl/`, `web/`, `db/`, and `docs/` matching the architecture doc's layout, plus a root `README.md` and a root `.env.example` with no secrets. Still missing: git history (`git log`) shows commits pushed straight to `main`, no feature branches or PRs, so the PR+review workflow is not in place; no DVC files (`.dvc`, `dvc.yaml`) or remote config exist yet.]**
5. 3 Dec: one-hour database handover to David. **[Partial — `etl/README.md` (written 3 Dec, matching the target date) is handover documentation for David: source-approval steps, load order, and verification queries. Whether the live one-hour session itself took place is not verifiable from the repo.]**

**Phase 2 – thin web slice (7 – 13 Dec, \~14 h)**

1. FastAPI: card search and a recommendations endpoint that calls Reut's baseline through the engine package and applies the ban-list legality filter. **[Done, against the local database — `backend/app/main.py` assembles a real FastAPI app (routers in `backend/app/routes/`, Pydantic models in `backend/app/schemas/`, logic in `backend/app/services/`) with `/health`, `/cards/search` and `/decks/recommendations`; verified live end-to-end (uvicorn + real HTTP requests + the real 14,683-card local database). `backend/app/services/legality_service.py` applies the same size/copy/Extra-Deck rules as `v_deck_legality` to the submitted (unsaved) deck, and the recommendations endpoint drops forbidden cards from its own suggestions too. Connection is env-driven (`backend/app/config.py` + `database.py`, `DATABASE_URL`) so pointing it at Neon is a config change, not code — but the real Neon connection string has not been plugged in or tested from this repo. The engine itself now lives in `ml/engine/` (its own top-level package, matching the architecture doc): `baseline.py` is a popularity/co-occurrence stand-in, and `recommender.py` is the stable import point `backend` calls — swap the one line in `recommender.py` once Reut delivers her real function; it is not her algorithm.]**
2. A minimal React page: paste or import a deck → top-K suggestions with a one-line reason → clear errors for unknown cards and illegal decks. **[Done — `web/` (Vite + React, renamed from `frontend/`) has `src/pages/Home.jsx` composing `src/components/{DeckInput,Recommendations,CardSearch}.jsx` via `src/services/api.js`: paste/parse a deck, submit it, and see legality status, violations, unknown-card warnings and Top-K recommendations with reasons. Verified live in a real browser against the running backend both before and after this restructure (`npm run build` and `npm run lint` succeed; manually exercised the legal, illegal and unknown-card paths).]**
3. pytest smoke tests and a GitHub Actions job that runs lint and tests on every pull request. **[Done — `backend/tests/test_api.py` (7 tests) passes both against the full local database and against a from-scratch database seeded only with `backend/tests/fixtures/seed.sql` (verified directly in a throwaway container, matching what CI will do). `.github/workflows/ci.yml` runs `ruff` + `pytest` (backend, with a Postgres service container) and `oxlint` + `npm run build` (frontend) on every PR to `main`; not yet verified running on GitHub itself since nothing has been pushed yet.]**
4. Measure response time on the slice (median and p95) for §5 Resources; take screenshots for the appendix. **[Partial — `backend/scripts/measure_latency.py` measures median/p95 and was run against the live local slice: `/health` 6.2 ms median / 32.8 ms p95, `/cards/search` 57.2 ms / 114.8 ms, `/decks/recommendations` 17.0 ms / 25.2 ms (n=50, local Postgres, not yet Neon — numbers will change once the slice talks to the hosted database). No screenshot files have been saved into the repo for the appendix yet, though the workflow was visually verified during this session.]**

**Phase 3 – system chapters (14 – 20 Dec, \~10 h)**

1. §5 architecture (\~2 pages): redraw the diagram as it runs now (sources → raw payloads → validation → PostgreSQL → training → model files → API → web), with the planned parts marked. **[Not started — the only architecture diagram in the repo (`docs/architecture/DeckMind_AI_Architecture.md`, dated 4 Nov 2026) still shows the target system, not the pipeline as it actually runs. Its "Repository layout" section was updated to match the real repo structure as part of this reorg, but the architecture diagram itself has not been redrawn.]**
2. §5 design decisions: trade-off tables for PostgreSQL + pgvector vs. MongoDB vs. a graph database; FastAPI vs. Django vs. Node; one service vs. a separate ML service; React vs. Streamlit. **[Partial — the existing architecture doc already has a design-decision table (DB choice, one backend vs. separate ML service), but it predates this plan (4 Nov 2026), is not in report form, and has no FastAPI vs. Django vs. Node or React vs. Streamlit comparison.]**
3. §5 resources: machines used, Reut's training times, slice latency, hosting cost options for the demo. **[Not started — no machine specs, training times, latency figures, or hosting-cost comparison are recorded anywhere in the repo.]**
4. §8 engineering (\~1 page): Git workflow, DVC, MLflow, tests and CI, planned README sections (purpose, quick start, data setup, training, API, structure, licences). **[Partial — Git workflow, Docker Compose for PostgreSQL (root `docker-compose.yml`), and a root `README.md` (purpose, repo layout, quick start, tests) now exist, plus `etl/README.md` for that component and CI (`.github/workflows/ci.yml`, lint + tests on PRs for both backend and web). Still missing: DVC, MLflow, and dedicated training/data-setup docs.]**
5. §9 (\~1.5 pages): a Gantt from January to the final submission (DAE, full web flow, user test, final pitch, final report) and a risk register (impact × likelihood, owner, trigger, Plan B). **[Not started — no Gantt chart exists; the architecture doc has a risk table but without impact×likelihood scoring, owners, triggers, or Plan B columns as this task requires.]**

**Phase 4 – assemble draft v1 (21 – 27 Dec, \~12 h)**

1. Write §1 executive summary (\~1 page) once the results are frozen on 20 Dec. **[Not started — `Interim_Report_Template.md` §1 is still a `[TBD]` placeholder.]**
2. Merge all sections by 27 Dec: one terminology list, numbered figures and tables, one reference list, cross-references. **[Not started — no merged draft exists, only the empty template.]**
3. Build the appendices: architecture diagram, ERD and data dictionary, EDA figures, web screenshots, and the AI-assistance disclosure the guidelines require (slide 31). **[Not started — no appendix content has been assembled.]**

**Phase 5 – review and submit (28 Dec – 13 Jan, \~10 h)**

1. 28 Dec – 1 Jan: everyone reviews two sections they did not write; Ziv tracks comments to closure. **[Not started — review phase has not begun.]**
2. Advisor meeting with draft v1; log the feedback and apply it. **[Not started — no draft v1 exists yet to review.]**
3. Trim the main body to at most 20 pages; move overflow to appendices. **[Not started.]**
4. 10 Jan content freeze; 11–12 Jan format and proofread the PDF; submit 13 Jan. **[Not started.]**

### Deliverables

- [ ] Report template, page budget, feedback log – 2 Dec *(partial — template and page budgets delivered via `Interim_Report_Template.md`, committed 3 Dec; no feedback-log file exists)*
- [ ] Advisor answer on the training-data question – 6 Dec *(not yet due; no evidence in the repo of advisor contact)*
- [ ] Repo layout, DVC, CI – 6 Dec (CI by 13 Dec) *(partial — repo now matches the architecture doc's full layout (`backend/`, `web/`, `ml/`, `etl/`, `db/`, `docs/`) plus a root README and `.github/workflows/ci.yml` running lint+tests on both backend and web; still missing: DVC, and no PR+review workflow — commits still go straight to `main`)*
- [ ] Working web slice with screenshots and latency – 13 Dec *(partial — backend, web, legality filter, and a placeholder recommender are built and verified end-to-end locally with real latency numbers; still missing: Neon wiring, Reut's real algorithm in place of the placeholder, saved screenshot files, and pushing this code to GitHub)*
- [ ] Draft §5 (system), §8, §9 – 20 Dec *(not started — template sections still `[TBD]`)*
- [ ] §1 + assembled draft v1 with appendices – 27 Dec *(not started)*
- [ ] Submitted report – 13 Jan *(not started)*

### Dependencies

- Needs from Reut: the baseline as an importable function by 10 Dec (for the slice); results, figures and run times on 20 Dec (for §1 and §5).
- Needs from David: terms table on 6 Dec; ERD, data dictionary and EDA figures on 20 Dec.
- Needs from all: section drafts on 27 Dec, reviews by 1 Jan.
- Gives to both: template (2 Dec), DVC and repo (6 Dec), advisor decisions (6 Dec), the database handover to David (3 Dec).
- Plan B: if the slice slips, show the API through its auto-generated docs page with a recorded request, and move the React page to January.

## Dependencies and hand-offs

The critical path runs through David's dated dataset on 13 Dec: Reut's experiments, the frozen results on 20 Dec, and Ziv's executive summary all wait on it.

&#91;embedded content: hand-offs between team members · 30 Nov to 13 Jan\]

If the 13 Dec hand-off slips by more than three days, Reut continues on the HF sample and David's Plan B (a hand-collected test set) starts at once, so the 27 Dec draft date holds.

## Assumptions and open decisions

- Hours are estimates for comparing load, not commitments; at the kickoff each of us states weekly availability, and tasks move if someone has less time.
- The role mapping (Reut = A, David = B, Ziv = C) follows our current work; the database moves from Ziv to David so each pillar has one owner.
- Open for the advisor by 6 Dec: may we train on the HF community corpus, or only use it for exploration and pipeline testing against 2025–2026 tournaments? Reut's split and David's collection target both depend on the answer.
- Not checked yet: whether a GitHub repo with real code already exists beyond the docs folder. If it does, Ziv's Phase 1 shrinks to DVC and CI.
- The numerical target is set from our own baseline spread plus the gains reported in the papers Reut reads; no target number is fixed in this plan on purpose.
