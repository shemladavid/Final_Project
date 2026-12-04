from fastapi import APIRouter, Depends

from ..database import get_conn
from ..schemas.card import CardOut
from ..services.card_service import search_cards

router = APIRouter(prefix="/cards", tags=["cards"])


@router.get("/search", response_model=list[CardOut])
def search(q: str, limit: int = 20, conn=Depends(get_conn)):
    with conn.cursor() as cur:
        return search_cards(cur, q, limit)
