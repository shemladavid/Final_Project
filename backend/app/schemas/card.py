from pydantic import BaseModel


class CardOut(BaseModel):
    card_id: int
    name: str
    kind: str
    is_extra_deck: bool | None
