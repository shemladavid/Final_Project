"""Export loaded decks for analysis (Reut): one row per deck and card, same shape as the deck CSV
plus the resolved ids, source, legality and card details.

Usage:
  python etl/export_decks.py decks_export.csv
  python etl/export_decks.py decks_export.csv --source "Konami YCS decklists" --verified-only
  python etl/export_decks.py decks_export.csv --cards cards_export.csv   # also the card catalog
"""
import argparse
import csv
import sys

from common import connect

DECKS_SQL = """
SELECT d.deck_id, d.external_id AS deck_key, d.name AS deck_name, s.name AS source, d.origin::text AS origin,
       d.results_verified, t.name AS event_name, d.event_date, t.tier::text AS event_tier, d.placement,
       d.placement_rank, d.source_archetype_label AS archetype_label, d.format::text AS format,
       b.effective_date AS banlist_date, dc.section::text AS section, dc.card_id, c.name AS card_name,
       dc.quantity, c.frame_type::text AS frame_type, a.name AS card_archetype, c.is_placeholder,
       l.is_legal, l.is_valid_partial
FROM decks d
JOIN deck_cards dc ON dc.deck_id = d.deck_id
JOIN cards c ON c.card_id = dc.card_id
LEFT JOIN archetypes a ON a.archetype_id = c.archetype_id
LEFT JOIN data_sources s ON s.source_id = d.source_id
LEFT JOIN tournaments t ON t.tournament_id = d.tournament_id
LEFT JOIN banlists b ON b.banlist_id = d.banlist_id
JOIN v_deck_legality l ON l.deck_id = d.deck_id
WHERE d.origin IN ('tournament', 'community')
  AND (%(source)s::text IS NULL OR s.name = %(source)s)
  AND (NOT %(verified)s OR d.results_verified)
ORDER BY d.event_date NULLS LAST, d.deck_id, dc.section, dc.card_id
"""

CARDS_SQL = """
SELECT c.card_id, c.name, c.kind::text, c.frame_type::text, c.type_line, c.race, c.attribute::text, c.level,
       c.link_rating, c.atk, c.def, c.pendulum_scale, a.name AS archetype, c.is_extra_deck, c.is_placeholder,
       c.tcg_release_date, c.description
FROM cards c LEFT JOIN archetypes a ON a.archetype_id = c.archetype_id ORDER BY c.card_id
"""


def dump(cur, path):
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow([d.name for d in cur.description])
        n = 0
        for row in cur:
            w.writerow(row)
            n += 1
    return n


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("out_csv")
    ap.add_argument("--source", help="only decks from this data_sources.name")
    ap.add_argument("--verified-only", action="store_true")
    ap.add_argument("--cards", help="also write the card catalog to this CSV")
    args = ap.parse_args()
    conn = connect()
    with conn.cursor() as cur:
        cur.execute(DECKS_SQL, {"source": args.source, "verified": args.verified_only})
        n = dump(cur, args.out_csv)
    print(f"Wrote {n} deck-card rows to {args.out_csv}")
    if args.cards:
        with conn.cursor() as cur:
            cur.execute(CARDS_SQL)
            print(f"Wrote {dump(cur, args.cards)} cards to {args.cards}")


if __name__ == "__main__":
    sys.exit(main())
