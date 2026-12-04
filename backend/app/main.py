from fastapi import Depends, FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .cards import get_active_banlist_id, resolve_card
from .db import get_conn
from .engine.baseline import recommend as baseline_recommend
from .legality import check_legality
from .schemas import (
    CardOut,
    LegalityViolation,
    RecommendationItem,
    RecommendRequest,
    RecommendResponse,
)

app = FastAPI(title="DeckMind AI API", version="0.1.0")

# ponytail: wide open for the demo slice, not a real deployment. Restrict
# allow_origins to the deployed frontend URL before shipping past this.
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/health")
def health(conn=Depends(get_conn)):
    with conn.cursor() as cur:
        cur.execute("SELECT 1")
        cur.fetchone()
    return {"status": "ok"}


@app.get("/cards/search", response_model=list[CardOut])
def search_cards(q: str, limit: int = 20, conn=Depends(get_conn)):
    q = q.strip()
    if not q:
        return []
    with conn.cursor() as cur:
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


@app.post("/decks/recommendations", response_model=RecommendResponse)
def recommend_deck(req: RecommendRequest, conn=Depends(get_conn)):
    resolved: list[dict] = []
    unknown: list[str] = []
    with conn.cursor() as cur:
        for line in req.cards:
            row = resolve_card(cur, line.name)
            if row is None:
                unknown.append(line.name)
                continue
            resolved.append({**row, "section": line.section, "quantity": line.quantity})

    banlist_id = get_active_banlist_id(conn, req.format)

    max_copies_by_card: dict[int, int] = {}
    if banlist_id is not None and resolved:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT card_id, max_copies FROM banlist_entries WHERE banlist_id = %s AND card_id = ANY(%s)",
                (banlist_id, [c["card_id"] for c in resolved]),
            )
            max_copies_by_card = {r["card_id"]: r["max_copies"] for r in cur.fetchall()}

    legality = check_legality(resolved, max_copies_by_card)

    known_main_ids = [c["card_id"] for c in resolved if c["section"] == "main"]
    already_have = {c["card_id"] for c in resolved}
    candidates = baseline_recommend(conn, known_main_ids, already_have, req.top_k * 2)

    forbidden: set[int] = set()
    if candidates and banlist_id is not None:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT card_id FROM banlist_entries WHERE banlist_id = %s AND card_id = ANY(%s) AND max_copies = 0",
                (banlist_id, [c["card_id"] for c in candidates]),
            )
            forbidden = {r["card_id"] for r in cur.fetchall()}

    recommendations = []
    for c in candidates:
        if c["card_id"] in forbidden:
            continue
        recommendations.append(RecommendationItem(**c))
        if len(recommendations) >= req.top_k:
            break

    return RecommendResponse(
        main_count=legality["main_count"],
        extra_count=legality["extra_count"],
        side_count=legality["side_count"],
        is_legal=legality["is_legal"],
        is_valid_partial=legality["is_valid_partial"],
        violations=[LegalityViolation(**v) for v in legality["violations"]],
        unknown_cards=unknown,
        recommendations=recommendations,
    )
