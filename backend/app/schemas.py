from typing import Literal

from pydantic import BaseModel, Field


class DeckCardIn(BaseModel):
    name: str
    section: Literal["main", "extra", "side"] = "main"
    quantity: int = Field(1, ge=1, le=3)


class RecommendRequest(BaseModel):
    cards: list[DeckCardIn] = Field(default_factory=list)
    format: Literal["tcg", "ocg", "goat", "master_duel", "genesys", "other"] = "tcg"
    top_k: int = Field(10, ge=1, le=50)


class CardOut(BaseModel):
    card_id: int
    name: str
    kind: str
    is_extra_deck: bool | None


class LegalityViolation(BaseModel):
    code: str
    message: str


class RecommendationItem(BaseModel):
    card_id: int
    name: str
    score: int
    reason: str


class RecommendResponse(BaseModel):
    main_count: int
    extra_count: int
    side_count: int
    is_legal: bool
    is_valid_partial: bool
    violations: list[LegalityViolation]
    unknown_cards: list[str]
    recommendations: list[RecommendationItem]
