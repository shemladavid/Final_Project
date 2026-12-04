// Parses a pasted plain-text deck list into the card rows the backend expects.
// Supported format (one card per line, optional section headers):
//   Main:
//   3 Dark Magician
//   1x Pot of Greed
//   Extra:
//   1 ABC-Dragon Buster
// A line with no leading quantity defaults to 1 copy in the current section.
export function parseDeckText(text) {
  const lines = text
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean);

  let section = "main";
  const cards = [];
  for (const line of lines) {
    const header = line.match(/^(main|extra|side)\s*(deck)?:?$/i);
    if (header) {
      section = header[1].toLowerCase();
      continue;
    }
    const withQty = line.match(/^(\d+)\s*x?\s+(.+)$/i);
    if (withQty) {
      cards.push({
        quantity: Math.min(3, parseInt(withQty[1], 10)),
        name: withQty[2].trim(),
        section,
      });
    } else {
      cards.push({ quantity: 1, name: line, section });
    }
  }
  return cards;
}
