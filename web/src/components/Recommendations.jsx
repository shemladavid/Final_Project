function legalityInfo(result) {
  if (result.is_legal) return { text: "Legal deck", tone: "ok", icon: "✓" };
  if (result.is_valid_partial) return { text: "Legal so far — partial deck", tone: "warn", icon: "…" };
  return { text: "Illegal deck", tone: "bad", icon: "✕" };
}

function StatChip({ label, count, max }) {
  const over = count > max;
  return (
    <span className={`stat-chip${over ? " over-limit" : ""}`}>
      {label}: <strong>{count}</strong>
      {over ? ` (max ${max})` : ""}
    </span>
  );
}

export default function Recommendations({ result }) {
  const legality = legalityInfo(result);

  return (
    <section className="panel">
      <h2 className="panel-title">Status</h2>

      <div className={`banner ${legality.tone}`}>
        <span className="icon">{legality.icon}</span>
        <span>{legality.text}</span>
      </div>
      <div className="status-row">
        <StatChip label="Main" count={result.main_count} max={60} />
        <StatChip label="Extra" count={result.extra_count} max={15} />
        <StatChip label="Side" count={result.side_count} max={15} />
      </div>

      {result.violations.length > 0 && (
        <div className="banner bad">
          <span className="icon">!</span>
          <div>
            <strong>Rule violations</strong>
            <ul>
              {result.violations.map((v, i) => (
                <li key={i}>{v.message}</li>
              ))}
            </ul>
          </div>
        </div>
      )}

      {result.unknown_cards.length > 0 && (
        <div className="banner warn">
          <span className="icon">?</span>
          <div>
            <strong>Could not find these cards</strong>
            <ul>
              {result.unknown_cards.map((name, i) => (
                <li key={i}>{name}</li>
              ))}
            </ul>
          </div>
        </div>
      )}

      <h2 className="panel-title" style={{ marginTop: "1.5rem" }}>
        Recommendations
      </h2>
      {result.recommendations.length === 0 ? (
        <p className="empty-state">No suggestions — try a different deck.</p>
      ) : (
        <ul className="recommendations">
          {result.recommendations.map((item) => (
            <li key={item.card_id} className="rec-card">
              <div className="rec-card-head">
                <span className="card-name">{item.name}</span>
                <span className="rec-score">{item.score}</span>
              </div>
              <span className="reason">{item.reason}</span>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
