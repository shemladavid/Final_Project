"""Card catalog lookups: free-text search and resolving a pasted card name
(possibly misspelled) to a catalog row."""


def search_cards(cur, q: str, limit: int) -> list[dict]:
    q = q.strip()
    if not q:
        return []
    cur.execute(
        """
        SELECT card_id, name, kind, is_extra_deck
        FROM cards
        WHERE name ILIKE %s OR similarity(name, %s) > 0.3
        ORDER BY similarity(name, %s) DESC, name
        LIMIT %s
        """,
        (f"%{q}%", q, q, limit),
    )
    return cur.fetchall()


def resolve_card(cur, raw_name: str) -> dict | None:
    name = raw_name.strip()
    if not name:
        return None

    cur.execute(
        "SELECT card_id, name, is_extra_deck FROM cards WHERE lower(name) = lower(%s)",
        (name,),
    )
    row = cur.fetchone()
    if row:
        return row

    # Fuzzy fallback for typos (pg_trgm, same approach as etl/loaders/load_decks.py).
    cur.execute(
        """
        SELECT card_id, name, is_extra_deck
        FROM cards
        WHERE similarity(name, %s) > 0.4
        ORDER BY similarity(name, %s) DESC
        LIMIT 1
        """,
        (name, name),
    )
    return cur.fetchone()
