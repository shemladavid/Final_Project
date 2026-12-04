"""Placeholder recommender — a popularity / co-occurrence baseline.

ponytail: this stands in for Reut's baseline (she owns the algorithm per the
work plan; Ziv integrates it). Swap her function in here with the same
signature — recommend(conn, known_main_ids, exclude_ids, limit) -> list of
{card_id, name, score, reason} — once she delivers it as an importable
function.
"""


def recommend(conn, known_main_ids: list[int], exclude_ids: set[int], limit: int) -> list[dict]:
    exclude_list = list(exclude_ids)
    with conn.cursor() as cur:
        rows: list[dict] = []
        if known_main_ids:
            cur.execute(
                """
                SELECT dc2.card_id, c.name, COUNT(DISTINCT dc2.deck_id) AS hits
                FROM deck_cards dc1
                JOIN deck_cards dc2 ON dc2.deck_id = dc1.deck_id AND dc2.section = 'main'
                JOIN cards c ON c.card_id = dc2.card_id
                WHERE dc1.card_id = ANY(%s) AND dc1.section = 'main'
                  AND dc2.card_id != ALL(%s)
                GROUP BY dc2.card_id, c.name
                ORDER BY hits DESC
                LIMIT %s
                """,
                (known_main_ids, exclude_list, limit),
            )
            rows = [
                {
                    "card_id": r["card_id"],
                    "name": r["name"],
                    "score": r["hits"],
                    "reason": f"Appears in {r['hits']} decks that also play at least one card already in your list.",
                }
                for r in cur.fetchall()
            ]

        if not rows:
            cur.execute(
                """
                SELECT dc.card_id, c.name, COUNT(DISTINCT dc.deck_id) AS hits
                FROM deck_cards dc
                JOIN cards c ON c.card_id = dc.card_id
                WHERE dc.section = 'main' AND dc.card_id != ALL(%s)
                GROUP BY dc.card_id, c.name
                ORDER BY hits DESC
                LIMIT %s
                """,
                (exclude_list, limit),
            )
            rows = [
                {
                    "card_id": r["card_id"],
                    "name": r["name"],
                    "score": r["hits"],
                    "reason": f"One of the most-played Main Deck cards in our database ({r['hits']} decks).",
                }
                for r in cur.fetchall()
            ]

        return rows
