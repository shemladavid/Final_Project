import { useState } from "react";
import { parseDeckText } from "./parseDeck";
import "./App.css";

const API_BASE = import.meta.env.VITE_API_BASE_URL || "http://127.0.0.1:8000";

const SAMPLE_DECK = "Main:\n3 Dark Magician\n1 Pot of Greed\n";

function legalityLabel(result) {
  if (result.is_legal) return { text: "Legal", tone: "ok" };
  if (result.is_valid_partial) return { text: "Legal so far (partial deck)", tone: "warn" };
  return { text: "Illegal", tone: "bad" };
}

export default function App() {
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
      const res = await fetch(`${API_BASE}/decks/recommendations`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ cards, top_k: Number(topK) || 10 }),
      });
      if (!res.ok) {
        throw new Error(`Backend returned ${res.status}`);
      }
      setResult(await res.json());
    } catch (err) {
      setError(err.message || "Could not reach the backend.");
    } finally {
      setLoading(false);
    }
  }

  return (
    <main className="page">
      <h1>DeckMind AI — thin slice</h1>
      <p className="subtitle">Paste a deck, get Top-K card suggestions with a reason for each.</p>

      <form onSubmit={handleSubmit} className="form">
        <label htmlFor="deck">Deck list</label>
        <textarea
          id="deck"
          rows={10}
          value={deckText}
          onChange={(e) => setDeckText(e.target.value)}
          placeholder="Main:\n3 Dark Magician\n..."
        />

        <label htmlFor="topk">Number of suggestions</label>
        <input
          id="topk"
          type="number"
          min={1}
          max={50}
          value={topK}
          onChange={(e) => setTopK(e.target.value)}
        />

        <button type="submit" disabled={loading}>
          {loading ? "Thinking…" : "Get recommendations"}
        </button>
      </form>

      {error && (
        <div className="banner bad">
          Could not get recommendations: {error}. Is the backend running at {API_BASE}?
        </div>
      )}

      {result && (
        <section className="results">
          <div className={`banner ${legalityLabel(result).tone}`}>
            {legalityLabel(result).text} — Main {result.main_count}, Extra {result.extra_count}, Side{" "}
            {result.side_count}
          </div>

          {result.violations.length > 0 && (
            <div className="banner bad">
              <strong>Rule violations:</strong>
              <ul>
                {result.violations.map((v, i) => (
                  <li key={i}>{v.message}</li>
                ))}
              </ul>
            </div>
          )}

          {result.unknown_cards.length > 0 && (
            <div className="banner warn">
              <strong>Could not find these cards:</strong>
              <ul>
                {result.unknown_cards.map((name, i) => (
                  <li key={i}>{name}</li>
                ))}
              </ul>
            </div>
          )}

          <h2>Recommendations</h2>
          {result.recommendations.length === 0 ? (
            <p>No suggestions — try a different deck.</p>
          ) : (
            <ul className="recommendations">
              {result.recommendations.map((item) => (
                <li key={item.card_id}>
                  <span className="card-name">{item.name}</span>
                  <span className="reason">{item.reason}</span>
                </li>
              ))}
            </ul>
          )}
        </section>
      )}
    </main>
  );
}
