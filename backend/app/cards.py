"""Resolve free-text card names (pasted by the user) to catalog rows, and
look up which ban list applies to a format."""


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

    # Fuzzy fallback for typos (pg_trgm, same approach as deckmind-etl/etl/load_decks.py).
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


def get_active_banlist_id(conn, fmt: str) -> int | None:
    with conn.cursor() as cur:
        cur.execute(
            "SELECT banlist_id FROM banlists WHERE format = %s ORDER BY effective_date DESC LIMIT 1",
            (fmt,),
        )
        row = cur.fetchone()
        return row["banlist_id"] if row else None
