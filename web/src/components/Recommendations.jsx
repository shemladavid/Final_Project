function legalityLabel(result) {
  if (result.is_legal) return { text: "Legal", tone: "ok" };
  if (result.is_valid_partial) return { text: "Legal so far (partial deck)", tone: "warn" };
  return { text: "Illegal", tone: "bad" };
}

export default function Recommendations({ result }) {
  const legality = legalityLabel(result);

  return (
    <section className="results">
      <div className={`banner ${legality.tone}`}>
        {legality.text} — Main {result.main_count}, Extra {result.extra_count}, Side{" "}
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
  );
}
