"""Load the full card catalog from the YGOPRODeck API v7 into the DeckMind database.

Fills: archetypes, cards, card_images, card_sets, card_printings, card_prices
(optional: a ban-list snapshot of today's status), plus ingestion_runs, raw_payloads
and data_quality_issues.

Usage:
  python etl/load_cards.py                      # download and load (one API call, ~1 more for sets)
  python etl/load_cards.py --banlist-snapshot   # also store today's TCG ban status as a ban list
  python etl/load_cards.py --from-file cardinfo.json   # load a saved API response instead
  python etl/load_cards.py --force              # load even if the API version is unchanged
"""
import argparse
import datetime as dt
import json
import sys

import httpx

from common import connect, finish_run, land_raw, log_issue, require_source, start_run

API = "https://db.ygoprodeck.com/api/v7"
SOURCE = "YGOPRODeck API v7"
HEADERS = {"User-Agent": "DeckMind-ETL/0.1 (university project)"}

FRAMES = {"normal", "effect", "ritual", "fusion", "synchro", "xyz", "link",
          "normal_pendulum", "effect_pendulum", "ritual_pendulum", "fusion_pendulum",
          "synchro_pendulum", "xyz_pendulum", "spell", "trap", "token", "skill"}
ATTRIBUTES = {"DARK", "LIGHT", "EARTH", "WATER", "FIRE", "WIND", "DIVINE"}
BAN_MAP = {"banned": "forbidden", "forbidden": "forbidden", "limited": "limited", "semi-limited": "semi_limited"}
VENDORS = {"cardmarket_price": ("cardmarket", "EUR"), "tcgplayer_price": ("tcgplayer", "USD"),
           "ebay_price": ("ebay", "USD"), "amazon_price": ("amazon", "USD"),
           "coolstuffinc_price": ("coolstuffinc", "USD")}


def get_json(client, path, **params):
    r = client.get(f"{API}/{path}", params=params, timeout=120)
    r.raise_for_status()
    return r.json()


def to_int(v, lo=None, hi=None):
    try:
        i = int(v)
    except (TypeError, ValueError):
        return None
    if (lo is not None and i < lo) or (hi is not None and i > hi):
        return None
    return i


def to_date(v):
    try:
        return dt.date.fromisoformat(str(v)[:10]) if v else None
    except ValueError:
        return None


def card_row(c, archetype_id, run_id):
    """Map one API card to a cards row; returns (row, problem) where problem is a string or None."""
    frame = (c.get("frameType") or "").lower()
    if frame not in FRAMES:
        return None, f"unknown frameType {c.get('frameType')!r}"
    kind = {"spell": "spell", "trap": "trap", "token": "token", "skill": "skill"}.get(frame, "monster")
    misc = (c.get("misc_info") or [{}])[0]
    is_monster = kind == "monster"
    attribute = c.get("attribute") if is_monster else None
    if attribute is not None and attribute not in ATTRIBUTES:
        attribute = None
    row = {
        "card_id": c["id"],
        "konami_id": to_int(misc.get("konami_id")),
        "name": c["name"].strip(),
        "kind": kind,
        "frame_type": frame,
        "type_line": c.get("type") or c.get("humanReadableCardType") or frame,
        "race": c.get("race"),
        "attribute": attribute,
        "level": to_int(c.get("level"), 0, 13) if is_monster and frame != "link" else None,
        "link_rating": to_int(c.get("linkval"), 1, 8) if frame == "link" else None,
        "link_markers": c.get("linkmarkers") if frame == "link" else None,
        "atk": to_int(c.get("atk"), 0) if is_monster else None,           # "?" or -1 -> NULL
        "def": to_int(c.get("def"), 0) if is_monster and frame != "link" else None,
        "pendulum_scale": to_int(c.get("scale"), 0, 13),
        "archetype_id": archetype_id,
        "description": c.get("desc") or "",
        "is_placeholder": c["name"].strip() == "???",
        "tcg_release_date": to_date(misc.get("tcg_date")),
        "ocg_release_date": to_date(misc.get("ocg_date")),
        "last_ingestion_run_id": run_id,
    }
    return row, None


UPSERT_CARD = """
INSERT INTO cards (card_id, konami_id, name, kind, frame_type, type_line, race, attribute, level,
                   link_rating, link_markers, atk, def, pendulum_scale, archetype_id, description,
                   is_placeholder, tcg_release_date, ocg_release_date, last_ingestion_run_id)
VALUES (%(card_id)s, %(konami_id)s, %(name)s, %(kind)s, %(frame_type)s, %(type_line)s, %(race)s,
        %(attribute)s, %(level)s, %(link_rating)s, %(link_markers)s, %(atk)s, %(def)s,
        %(pendulum_scale)s, %(archetype_id)s, %(description)s, %(is_placeholder)s,
        %(tcg_release_date)s, %(ocg_release_date)s, %(last_ingestion_run_id)s)
ON CONFLICT (card_id) DO UPDATE SET
  konami_id = EXCLUDED.konami_id, name = EXCLUDED.name, kind = EXCLUDED.kind,
  frame_type = EXCLUDED.frame_type, type_line = EXCLUDED.type_line, race = EXCLUDED.race,
  attribute = EXCLUDED.attribute, level = EXCLUDED.level, link_rating = EXCLUDED.link_rating,
  link_markers = EXCLUDED.link_markers, atk = EXCLUDED.atk, def = EXCLUDED.def,
  pendulum_scale = EXCLUDED.pendulum_scale, archetype_id = EXCLUDED.archetype_id,
  description = EXCLUDED.description, is_placeholder = EXCLUDED.is_placeholder,
  tcg_release_date = EXCLUDED.tcg_release_date, ocg_release_date = EXCLUDED.ocg_release_date,
  last_ingestion_run_id = EXCLUDED.last_ingestion_run_id, updated_at = now()
"""


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--from-file", help="saved cardinfo.php?misc=yes response (JSON) instead of downloading")
    ap.add_argument("--sets-file", help="saved cardsets.php response (JSON), optional")
    ap.add_argument("--force", action="store_true", help="load even if the API database version is unchanged")
    ap.add_argument("--banlist-snapshot", action="store_true",
                    help="store today's TCG ban status from the API as a ban list dated today")
    ap.add_argument("--allow-pending", action="store_true", help="local testing only: ignore the terms review")
    args = ap.parse_args()

    conn = connect()
    source_id = require_source(conn, SOURCE, args.allow_pending)
    today = dt.date.today()

    version, sets_payload = None, None
    if args.from_file:
        with open(args.from_file, encoding="utf-8") as f:
            payload = json.load(f)
        if args.sets_file:
            with open(args.sets_file, encoding="utf-8") as f:
                sets_payload = json.load(f)
    else:
        with httpx.Client(headers=HEADERS, follow_redirects=True) as client:
            ver = get_json(client, "checkDBVer.php")
            version = (ver[0] if isinstance(ver, list) else ver).get("database_version")
            last = conn.execute(
                "SELECT source_version FROM ingestion_runs WHERE source_id = %s AND job_name = 'cards_full_sync' "
                "AND status = 'succeeded' ORDER BY started_at DESC LIMIT 1", (source_id,)).fetchone()
            if last and last[0] == version and not args.force:
                print(f"Card database unchanged (version {version}); nothing to do. Use --force to reload.")
                return
            print("Downloading cardinfo.php?misc=yes ...")
            payload = get_json(client, "cardinfo.php", misc="yes")
            try:
                sets_payload = get_json(client, "cardsets.php")
            except httpx.HTTPError as e:
                print(f"cardsets.php failed ({e}); set sizes and dates will be empty.")

    cards = payload["data"] if isinstance(payload, dict) else payload
    run_id = start_run(conn, source_id, "cards_full_sync", version)
    upserted = rejected = 0
    try:
        # sets first (names, prefixes, sizes, release dates)
        set_ids = {}
        for s in sets_payload or []:
            sid = conn.execute(
                "INSERT INTO card_sets (set_name, set_code, num_cards, tcg_release_date) VALUES (%s, %s, %s, %s) "
                "ON CONFLICT (set_name) DO UPDATE SET set_code = EXCLUDED.set_code, num_cards = EXCLUDED.num_cards, "
                "tcg_release_date = EXCLUDED.tcg_release_date RETURNING set_id",
                (s["set_name"], s.get("set_code"), to_int(s.get("num_of_cards"), 0), to_date(s.get("tcg_date"))),
            ).fetchone()[0]
            set_ids[s["set_name"]] = sid

        archetype_ids = {}
        seen_names = {}
        banlist_id = None
        if args.banlist_snapshot:
            banlist_id = conn.execute(
                "INSERT INTO banlists (format, effective_date, source_url, notes) VALUES ('tcg', %s, %s, %s) "
                "ON CONFLICT (format, effective_date) DO UPDATE SET notes = EXCLUDED.notes RETURNING banlist_id",
                (today, API + "/cardinfo.php",
                 f"Snapshot of the TCG status in YGOPRODeck banlist_info on {today}. "
                 "Replace with the official dated history for past events."),
            ).fetchone()[0]
            conn.execute("DELETE FROM banlist_entries WHERE banlist_id = %s", (banlist_id,))

        for i, c in enumerate(cards, 1):
            raw_id = land_raw(conn, run_id, "card", c.get("id"), c)
            name = (c.get("name") or "").strip()
            if not name or "id" not in c:
                log_issue(conn, run_id, "card", c.get("id"), "missing_field", "error",
                          {"problem": "card without id or name"}, raw_id)
                rejected += 1
                continue
            if name in seen_names and seen_names[name] != c["id"]:
                log_issue(conn, run_id, "card", c["id"], "ambiguous_card_name", "error",
                          {"name": name, "kept_card_id": seen_names[name]}, raw_id)
                rejected += 1
                continue
            seen_names[name] = c["id"]

            arch = c.get("archetype")
            if arch and arch not in archetype_ids:
                archetype_ids[arch] = conn.execute(
                    "INSERT INTO archetypes (name) VALUES (%s) ON CONFLICT (name) DO UPDATE SET name = EXCLUDED.name "
                    "RETURNING archetype_id", (arch,)).fetchone()[0]
            row, problem = card_row(c, archetype_ids.get(arch), run_id)
            if problem:
                log_issue(conn, run_id, "card", c["id"], "schema_violation", "error", {"problem": problem}, raw_id)
                rejected += 1
                continue
            try:
                with conn.transaction():
                    conn.execute(UPSERT_CARD, row)
                    for k, img in enumerate(c.get("card_images") or []):
                        conn.execute(
                            "INSERT INTO card_images (image_id, card_id, is_primary, source_url) VALUES (%s, %s, %s, %s) "
                            "ON CONFLICT (image_id) DO UPDATE SET card_id = EXCLUDED.card_id, "
                            "source_url = EXCLUDED.source_url",
                            (img["id"], c["id"], img["id"] == c["id"] or (k == 0 and not any(
                                x["id"] == c["id"] for x in c["card_images"])), img.get("image_url") or ""))
                    for p in c.get("card_sets") or []:
                        sname = p.get("set_name")
                        if not sname:
                            continue
                        if sname not in set_ids:
                            set_ids[sname] = conn.execute(
                                "INSERT INTO card_sets (set_name, set_code) VALUES (%s, %s) ON CONFLICT (set_name) "
                                "DO UPDATE SET set_name = EXCLUDED.set_name RETURNING set_id",
                                (sname, (p.get("set_code") or "").split("-")[0] or None)).fetchone()[0]
                        conn.execute(
                            "INSERT INTO card_printings (card_id, set_id, print_code, rarity, rarity_code) "
                            "VALUES (%s, %s, %s, %s, %s) ON CONFLICT DO NOTHING",
                            (c["id"], set_ids[sname], p.get("set_code") or "", p.get("set_rarity") or "Unknown",
                             p.get("set_rarity_code")))
                    for vendor_key, (vendor, cur) in VENDORS.items():
                        price = (c.get("card_prices") or [{}])[0].get(vendor_key)
                        try:
                            price = float(price)
                        except (TypeError, ValueError):
                            continue
                        if price > 0:   # 0.00 means "no price" in the API
                            conn.execute(
                                "INSERT INTO card_prices (card_id, vendor, price, currency, captured_on) "
                                "VALUES (%s, %s, %s, %s, %s) ON CONFLICT (card_id, vendor, captured_on) "
                                "DO UPDATE SET price = EXCLUDED.price", (c["id"], vendor, price, cur, today))
                    ban = BAN_MAP.get(str((c.get("banlist_info") or {}).get("ban_tcg", "")).lower())
                    if banlist_id and ban:
                        conn.execute("INSERT INTO banlist_entries (banlist_id, card_id, status) VALUES (%s, %s, %s)",
                                     (banlist_id, c["id"], ban))
                upserted += 1
            except Exception as e:   # one bad card must not stop the whole catalog
                log_issue(conn, run_id, "card", c["id"], "schema_violation", "error",
                          {"problem": str(e).splitlines()[0], "name": name}, raw_id)
                rejected += 1
            if row["is_placeholder"]:
                log_issue(conn, run_id, "card", c["id"], "placeholder_card", "info",
                          {"name": name, "note": "kept and flagged; excluded from training"}, raw_id)
            if i % 2000 == 0:
                conn.commit()
                print(f"  {i} cards processed ...")
        conn.commit()
        finish_run(conn, run_id, "succeeded", len(cards), upserted, rejected)
    except Exception as e:
        conn.rollback()
        finish_run(conn, run_id, "failed", len(cards), upserted, rejected, str(e)[:500])
        raise

    n_cards, n_img, n_print = conn.execute(
        "SELECT (SELECT count(*) FROM cards), (SELECT count(*) FROM card_images), "
        "(SELECT count(*) FROM card_printings)").fetchone()
    print(f"Run {run_id}: {upserted} cards loaded, {rejected} rejected (see data_quality_issues).")
    print(f"Database now holds {n_cards} cards, {n_img} artworks, {n_print} printings.")
    if banlist_id:
        n_ban = conn.execute("SELECT count(*) FROM banlist_entries WHERE banlist_id = %s", (banlist_id,)).fetchone()[0]
        print(f"Ban-list snapshot {today}: {n_ban} cards with a TCG limit.")


if __name__ == "__main__":
    sys.exit(main())
