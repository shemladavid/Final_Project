"""Deck-building rules (size limits, copy limits, Extra Deck placement),
applied to a deck the user just pasted — so it has no deck_id yet and the
database's own `v_deck_legality` view (db/schema.sql) can't be queried
directly.

ponytail: this re-derives the same thresholds as that view in Python instead
of inserting+rolling-back a temp deck row to reuse the view's SQL. Upgrade
path if the two ever drift: extract the rule logic into a SQL function both
the view and this module call.
"""


def get_active_banlist_id(conn, fmt: str) -> int | None:
    with conn.cursor() as cur:
        cur.execute(
            "SELECT banlist_id FROM banlists WHERE format = %s ORDER BY effective_date DESC LIMIT 1",
            (fmt,),
        )
        row = cur.fetchone()
        return row["banlist_id"] if row else None


def get_max_copies(conn, banlist_id: int | None, card_ids: list[int]) -> dict[int, int]:
    if banlist_id is None or not card_ids:
        return {}
    with conn.cursor() as cur:
        cur.execute(
            "SELECT card_id, max_copies FROM banlist_entries WHERE banlist_id = %s AND card_id = ANY(%s)",
            (banlist_id, card_ids),
        )
        return {r["card_id"]: r["max_copies"] for r in cur.fetchall()}


def filter_forbidden(conn, banlist_id: int | None, card_ids: list[int]) -> set[int]:
    """Card ids among `card_ids` that are forbidden (max_copies = 0) on this banlist."""
    if banlist_id is None or not card_ids:
        return set()
    with conn.cursor() as cur:
        cur.execute(
            "SELECT card_id FROM banlist_entries WHERE banlist_id = %s AND card_id = ANY(%s) AND max_copies = 0",
            (banlist_id, card_ids),
        )
        return {r["card_id"] for r in cur.fetchall()}


def check_legality(cards: list[dict], max_copies_by_card: dict[int, int]) -> dict:
    """cards: resolved rows with card_id, name, section, quantity, is_extra_deck."""
    main_count = sum(c["quantity"] for c in cards if c["section"] == "main")
    extra_count = sum(c["quantity"] for c in cards if c["section"] == "extra")
    side_count = sum(c["quantity"] for c in cards if c["section"] == "side")

    names: dict[int, str] = {}
    totals: dict[int, int] = {}
    in_extra: dict[int, bool] = {}
    in_main: dict[int, bool] = {}
    is_extra_card: dict[int, bool] = {}
    for c in cards:
        cid = c["card_id"]
        names[cid] = c["name"]
        totals[cid] = totals.get(cid, 0) + c["quantity"]
        is_extra_card[cid] = bool(c["is_extra_deck"])
        if c["section"] == "extra":
            in_extra[cid] = True
        if c["section"] == "main":
            in_main[cid] = True

    violations = []
    copy_violations = 0
    section_violations = 0
    for cid, qty in totals.items():
        name = names[cid]
        max_copies = max_copies_by_card.get(cid, 3)
        if qty > max_copies:
            copy_violations += 1
            violations.append(
                {
                    "code": "copy_violation",
                    "message": f"{name}: {qty} copies exceeds the limit of {max_copies}",
                }
            )
        if in_extra.get(cid) and not is_extra_card.get(cid):
            section_violations += 1
            violations.append(
                {
                    "code": "section_violation",
                    "message": f"{name} is not a Fusion/Synchro/Xyz/Link monster but was placed in the Extra Deck",
                }
            )
        if in_main.get(cid) and is_extra_card.get(cid):
            section_violations += 1
            violations.append(
                {
                    "code": "section_violation",
                    "message": f"{name} is a Fusion/Synchro/Xyz/Link monster but was placed in the Main Deck",
                }
            )

    is_legal = (
        40 <= main_count <= 60
        and extra_count <= 15
        and side_count <= 15
        and copy_violations == 0
        and section_violations == 0
    )
    is_valid_partial = (
        main_count <= 60
        and extra_count <= 15
        and side_count <= 15
        and copy_violations == 0
        and section_violations == 0
    )

    return {
        "main_count": main_count,
        "extra_count": extra_count,
        "side_count": side_count,
        "is_legal": is_legal,
        "is_valid_partial": is_valid_partial,
        "violations": violations,
    }
