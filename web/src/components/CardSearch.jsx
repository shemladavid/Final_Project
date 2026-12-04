import { useState } from "react";
import { searchCards } from "../services/api";

// Small standalone lookup to check a card's exact name before pasting it
// into the deck list below — not wired into the recommendations flow.
export default function CardSearch() {
  const [query, setQuery] = useState("");
  const [results, setResults] = useState(null);

  async function handleSearch(e) {
    e.preventDefault();
    if (!query.trim()) {
      setResults(null);
      return;
    }
    try {
      setResults(await searchCards(query));
    } catch {
      setResults([]);
    }
  }

  return (
    <section className="panel">
      <h2 className="panel-title">Look up a card</h2>
      <form onSubmit={handleSearch}>
        <div className="card-search-row">
          <input
            id="card-search"
            type="text"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="e.g. Dark Magician"
          />
          <button type="submit" className="btn-secondary">
            Search
          </button>
        </div>
      </form>
      {results !== null && results.length === 0 && (
        <p className="card-search-empty">No cards matched.</p>
      )}
      {results !== null && results.length > 0 && (
        <ul className="card-search-results">
          {results.map((c) => (
            <li key={c.card_id}>{c.name}</li>
          ))}
        </ul>
      )}
    </section>
  );
}
