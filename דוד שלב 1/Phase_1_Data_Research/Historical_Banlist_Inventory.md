# Historical banlist source inventory — not importable data
Official TCG archive: https://www.yugioh-card.com/eu/play/forbidden-and-limited-list/ . The archive selector shows December 2024, April 2025, September 2025, October 2025, February 2026, May 2026, September 2026 and October 2026. All eight publication periods must be checked for the proposed window, including the predecessor effective on 1 January 2025. Exact dates for the first six periods have not been verified in this run. Do not substitute Asian OCG or AE lists.

Verified effective dates and exceptions:
- 2026-09-21: https://www.yugioh-card.com/en/limited/list_2026-09-21/ ; Mind Master and Elder Entity Norden remain forbidden until 2026-09-28, then become unlimited.
- 2026-10-19: https://www.yugioh-card.com/en/limited/list_2026-10-19/ ; Perfectron Hydradrive Dragon change is delayed until 2026-11-11. Verify the prior and new status before constructing snapshots.

The schema has no per-entry effective date, so represent delayed changes as additional full snapshots (September 28 and November 11), not as overlapping partial lists. Verify all other delayed changes and regional exceptions. The current archive alone cannot validate past decks. Full card rows were not extracted: direct HTTP retrieval failed in the file-generation environment. No empty or partial list should be loaded as a complete snapshot.

## 3 December status
The September 21 and October 19 effective dates and three delayed changes were reiterated in the latest research update; the other six periods and all remaining exceptions still need verification. The reported direct retrieval attempt failed at DNS resolution. No complete snapshot or importable CSV has been produced.
