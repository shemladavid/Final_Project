const API_BASE = import.meta.env.VITE_API_BASE_URL || "http://127.0.0.1:8000";

export async function searchCards(query, limit = 10) {
  const res = await fetch(
    `${API_BASE}/cards/search?q=${encodeURIComponent(query)}&limit=${limit}`
  );
  if (!res.ok) throw new Error(`Backend returned ${res.status}`);
  return res.json();
}

export async function getRecommendations(cards, topK) {
  const res = await fetch(`${API_BASE}/decks/recommendations`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ cards, top_k: Number(topK) || 10 }),
  });
  if (!res.ok) throw new Error(`Backend returned ${res.status}`);
  return res.json();
}

export { API_BASE };
