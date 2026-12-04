const PLACEHOLDER = "Main:\n3 Dark Magician\n...";

export default function DeckInput({ deckText, setDeckText, topK, setTopK, onSubmit, loading }) {
  return (
    <section className="panel">
      <h2 className="panel-title">Your deck</h2>
      <form onSubmit={onSubmit}>
        <div className="field">
          <label htmlFor="deck">Deck list</label>
          <textarea
            id="deck"
            rows={10}
            value={deckText}
            onChange={(e) => setDeckText(e.target.value)}
            placeholder={PLACEHOLDER}
          />
        </div>

        <div className="field">
          <label htmlFor="topk">Number of suggestions</label>
          <input
            id="topk"
            type="number"
            min={1}
            max={50}
            value={topK}
            onChange={(e) => setTopK(e.target.value)}
          />
        </div>

        <button type="submit" className="btn-primary" disabled={loading}>
          {loading && <span className="spinner" aria-hidden="true" />}
          {loading ? "Thinking…" : "Get recommendations"}
        </button>
      </form>
    </section>
  );
}
