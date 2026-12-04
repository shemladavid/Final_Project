from fastapi import APIRouter, Depends

from ..database import get_conn
from ..schemas.deck import RecommendRequest, RecommendResponse
from ..services.recommendation_service import get_recommendations

router = APIRouter(prefix="/decks", tags=["recommendations"])


@router.post("/recommendations", response_model=RecommendResponse)
def recommend(req: RecommendRequest, conn=Depends(get_conn)):
    return get_recommendations(conn, req)
