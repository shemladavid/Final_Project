from ml.engine.recommender import recommend as engine_recommend

from ..schemas.deck import (
    LegalityViolation,
    RecommendationItem,
    RecommendRequest,
    RecommendResponse,
)
from . import legality_service
from .card_service import resolve_card


def get_recommendations(conn, req: RecommendRequest) -> RecommendResponse:
    resolved: list[dict] = []
    unknown: list[str] = []
    with conn.cursor() as cur:
        for line in req.cards:
            row = resolve_card(cur, line.name)
            if row is None:
                unknown.append(line.name)
                continue
            resolved.append({**row, "section": line.section, "quantity": line.quantity})

    banlist_id = legality_service.get_active_banlist_id(conn, req.format)
    max_copies_by_card = legality_service.get_max_copies(
        conn, banlist_id, [c["card_id"] for c in resolved]
    )
    legality = legality_service.check_legality(resolved, max_copies_by_card)

    known_main_ids = [c["card_id"] for c in resolved if c["section"] == "main"]
    already_have = {c["card_id"] for c in resolved}
    candidates = engine_recommend(conn, known_main_ids, already_have, req.top_k * 2)

    forbidden = legality_service.filter_forbidden(
        conn, banlist_id, [c["card_id"] for c in candidates]
    )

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
