"""Smoke tests for the thin web slice. Integration, not mocked: they run
against the real local DeckMind database (`docker compose up -d` from the
repo root first — see etl/README.md). Run with `pytest backend/tests/` from
the repo root so `backend` and `ml` resolve as sibling packages.
"""

from backend.app.main import app
from fastapi.testclient import TestClient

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
    assert any(v["code"] == "copy_violation" for v in body["violations"])


def test_extra_deck_card_in_main_is_a_section_violation():
    r = client.post(
        "/decks/recommendations",
        json={"cards": [{"name": "ABC-Dragon Buster", "section": "main", "quantity": 1}]},
    )
    assert r.status_code == 200
    body = r.json()
    assert any(v["code"] == "section_violation" for v in body["violations"])
