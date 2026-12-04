"""Smoke tests for the thin web slice. Integration, not mocked: they run
against the real local DeckMind database (`docker compose up -d` from the
repo root first — see etl/README.md). Run with `pytest backend/tests/` from
the repo root so `backend` and `ml` resolve as sibling packages.
"""

from fastapi.testclient import TestClient

from backend.app.main import app

client = TestClient(app)


def test_health():
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json()["status"] == "ok"


def test_search_cards_finds_known_card():
    r = client.get("/cards/search", params={"q": "Dark Magician"})
    assert r.status_code == 200
    names = [c["name"] for c in r.json()]
    assert any("Dark Magician" in n for n in names)


def test_search_cards_empty_query_returns_empty():
    r = client.get("/cards/search", params={"q": ""})
    assert r.status_code == 200
    assert r.json() == []


def test_recommendations_reports_unknown_card():
    r = client.post(
        "/decks/recommendations",
        json={"cards": [{"name": "Totally Not A Real Card XYZ123", "section": "main", "quantity": 1}]},
    )
    assert r.status_code == 200
    body = r.json()
    assert "Totally Not A Real Card XYZ123" in body["unknown_cards"]


def test_recommendations_returns_suggestions_with_reasons():
    r = client.post(
        "/decks/recommendations",
        json={"cards": [{"name": "Dark Magician", "section": "main", "quantity": 1}], "top_k": 5},
    )
    assert r.status_code == 200
    body = r.json()
    assert 0 < len(body["recommendations"]) <= 5
    assert all(item["reason"] for item in body["recommendations"])


def test_forbidden_card_makes_deck_illegal():
    r = client.post(
        "/decks/recommendations",
        json={"cards": [{"name": "Agido the Ancient Sentinel", "section": "main", "quantity": 1}]},
    )
    assert r.status_code == 200
    body = r.json()
    assert body["is_legal"] is False
    violation = next(v for v in body["violations"] if v["code"] == "copy_violation")
    assert "Agido the Ancient Sentinel" in violation["message"]


def test_extra_deck_card_in_main_is_a_section_violation():
    r = client.post(
        "/decks/recommendations",
        json={"cards": [{"name": "ABC-Dragon Buster", "section": "main", "quantity": 1}]},
    )
    assert r.status_code == 200
    body = r.json()
    violation = next(v for v in body["violations"] if v["code"] == "section_violation")
    assert "ABC-Dragon Buster" in violation["message"]


def test_recommendations_widen_the_search_when_candidates_are_forbidden(monkeypatch):
    # 3 of every 4 candidates are forbidden (card_id 62320425 = Agido the
    # Ancient Sentinel); only every 4th is a legal card (2314238 = Dark
    # Magic Attack). At the first fetch_limit (top_k*2 = 6) that yields just
    # 1 legal card, short of top_k=3 — the service must widen the fetch to
    # find enough, not return an undersized list.
    def fake_recommend(conn, known_main_ids, exclude_ids, limit):
        return [
            {"card_id": 2314238, "name": "Dark Magic Attack", "score": 1, "reason": "x"}
            if i % 4 == 0
            else {"card_id": 62320425, "name": "Agido the Ancient Sentinel", "score": 1, "reason": "x"}
            for i in range(limit)
        ]

    import backend.app.services.recommendation_service as svc

    monkeypatch.setattr(svc, "engine_recommend", fake_recommend)

    r = client.post(
        "/decks/recommendations",
        json={"cards": [{"name": "Dark Magician", "section": "main", "quantity": 1}], "top_k": 3},
    )
    assert r.status_code == 200
    recs = r.json()["recommendations"]
    assert len(recs) == 3
    assert all(item["card_id"] == 2314238 for item in recs)
