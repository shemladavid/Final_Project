from fastapi import Depends, FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .database import get_conn
from .routes import cards, recommendations

app = FastAPI(title="DeckMind AI API", version="0.1.0")

# ponytail: wide open for the demo slice, not a real deployment. Restrict
# allow_origins to the deployed frontend URL before shipping past this.
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(cards.router)
app.include_router(recommendations.router)


@app.get("/health")
def health(conn=Depends(get_conn)):
    with conn.cursor() as cur:
        cur.execute("SELECT 1")
        cur.fetchone()
    return {"status": "ok"}
