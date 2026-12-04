-- Ad-hoc checks against the DeckMind database, moved here from etl/README.md.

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
