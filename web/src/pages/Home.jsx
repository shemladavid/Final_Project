import { useState } from "react";
import CardSearch from "../components/CardSearch";
import DeckInput from "../components/DeckInput";
import Recommendations from "../components/Recommendations";
import { parseDeckText } from "../parseDeck";
import { getRecommendations, API_BASE } from "../services/api";

const SAMPLE_DECK = "Main:\n3 Dark Magician\n1 Pot of Greed\n";

export default function Home() {
  const [deckText, setDeckText] = useState(SAMPLE_DECK);
  const [topK, setTopK] = useState(10);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState(null);
  const [result, setResult] = useState(null);

  async function handleSubmit(e) {
    e.preventDefault();
    setLoading(true);
    setError(null);
    setResult(null);
    try {
      const cards = parseDeckText(deckText);
      setResult(await getRecommendations(cards, topK));
    } catch (err) {
      setError(err.message || "Could not reach the backend.");
    } finally {
      setLoading(false);
    }
  }

  return (
    <main className="page">
      <header className="app-header">
        <h1>
          Deck<span className="accent">Mind</span> AI
        </h1>
        <p className="subtitle">Paste a deck, get Top-K card suggestions with a reason for each.</p>
      </header>

      <div className="layout">
        <div>
          <CardSearch />
          <DeckInput
            deckText={deckText}
            setDeckText={setDeckText}
            topK={topK}
            setTopK={setTopK}
            onSubmit={handleSubmit}
            loading={loading}
          />
        </div>

        <div>
          {error && (
            <div className="banner bad">
              <span className="icon">✕</span>
              <span>
                Could not get recommendations: {error}. Is the backend running at {API_BASE}?
              </span>
            </div>
          )}

          {result && <Recommendations result={result} />}

          {!result && !error && (
            <div className="results-placeholder">
              Your deck's legality and card suggestions will show up here.
            </div>
          )}
        </div>
      </div>
    </main>
  );
}
