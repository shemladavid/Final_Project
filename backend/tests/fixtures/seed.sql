-- Minimal, deterministic fixture for tests/CI: the same four cards that
-- backend/tests/test_api.py exercises locally against the real catalog, so
-- the same test file runs unmodified against either a full local database
-- or this tiny fixture (applied on top of deckmind-etl/db/init/01_schema.sql,
-- which already seeds `data_sources`).

INSERT INTO cards (card_id, name, kind, frame_type, type_line, race, attribute, level, atk, def, description) VALUES
  (46986420, 'Dark Magician', 'monster', 'normal', 'Normal Monster', 'Spellcaster', 'DARK', 7, 2500, 2100,
   'The ultimate wizard in terms of attack and defense.'),
  (2314238, 'Dark Magic Attack', 'spell', 'spell', 'Spell Card', 'Normal', NULL, NULL, NULL, NULL,
   'If you control "Dark Magician": Destroy all Spells and Traps your opponent controls.'),
  (62320425, 'Agido the Ancient Sentinel', 'monster', 'effect', 'Effect Monster', 'Fairy', 'EARTH', 4, 1500, 1300,
   'Special Summon effect (fixture copy, text trimmed).'),
  (1561110, 'ABC-Dragon Buster', 'monster', 'fusion', 'Fusion Monster', 'Machine', 'LIGHT', 8, 3000, 2800,
   'Fusion Summoned card (fixture copy, text trimmed).')
ON CONFLICT (card_id) DO NOTHING;

INSERT INTO banlists (format, effective_date)
VALUES ('tcg', CURRENT_DATE)
ON CONFLICT (format, effective_date) DO NOTHING;

INSERT INTO banlist_entries (banlist_id, card_id, status)
SELECT banlist_id, 62320425, 'forbidden'
FROM banlists WHERE format = 'tcg' ORDER BY effective_date DESC LIMIT 1
ON CONFLICT (banlist_id, card_id) DO NOTHING;

-- Two tiny community decks so the co-occurrence baseline has something to rank.
INSERT INTO decks (origin, source_id, external_id, name, content_hash)
SELECT 'community', source_id, 'fixture-1', 'Fixture deck 1', encode(sha256('fixture-deck-1'::bytea), 'hex')
FROM data_sources LIMIT 1
ON CONFLICT (source_id, external_id) DO NOTHING;

INSERT INTO decks (origin, source_id, external_id, name, content_hash)
SELECT 'community', source_id, 'fixture-2', 'Fixture deck 2', encode(sha256('fixture-deck-2'::bytea), 'hex')
FROM data_sources LIMIT 1
ON CONFLICT (source_id, external_id) DO NOTHING;

INSERT INTO deck_cards (deck_id, card_id, section, quantity)
SELECT d.deck_id, v.card_id, 'main', v.quantity
FROM decks d
JOIN (VALUES ('fixture-1', 46986420, 3), ('fixture-1', 2314238, 1),
             ('fixture-2', 46986420, 1), ('fixture-2', 2314238, 1))
  AS v(external_id, card_id, quantity) ON v.external_id = d.external_id
ON CONFLICT (deck_id, card_id, section) DO NOTHING;
