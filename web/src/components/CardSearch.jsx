import { useState } from "react";
import { searchCards } from "../services/api";

// Small standalone lookup to check a card's exact name before pasting it
// into the deck list below — not wired into the recommendations flow.
export default function CardSearch() {
  const [query, setQuery] = useState("");
  const [results, setResults] = useState([]);

  async function handleSearch(e) {
    e.preventDefault();
    if (!query.trim()) {
      setResults([]);
      return;
    }
    try {
      setResults(await searchCards(query));
    } catch {
      setResults([]);
    }
  }

  return (
    <form onSubmit={handleSearch} className="card-search">
      <label htmlFor="card-search">Look up a card name</label>
      <div className="card-search-row">
        <input
          id="card-search"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="e.g. Dark Magician"
        />
        <button type="submit">Search</button>
      </div>
      {results.length > 0 && (
        <ul className="card-search-results">
          {results.map((c) => (
            <li key={c.card_id}>{c.name}</li>
          ))}
        </ul>
      )}
    </form>
  );
}
