const PLACEHOLDER = "Main:\n3 Dark Magician\n...";

export default function DeckInput({ deckText, setDeckText, topK, setTopK, onSubmit, loading }) {
  return (
    <form onSubmit={onSubmit} className="form">
      <label htmlFor="deck">Deck list</label>
      <textarea
        id="deck"
        rows={10}
        value={deckText}
        onChange={(e) => setDeckText(e.target.value)}
        placeholder={PLACEHOLDER}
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
  );
}
