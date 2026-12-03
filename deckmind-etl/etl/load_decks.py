"""Load decks into the DeckMind database from the team's deck CSV format or from .ydk files.

Deck CSV (one row per card line; see templates/decks_template.csv):
  deck_key        required  stable id of the deck within this source, e.g. ycs-houston-2026-01
  deck_name       optional  defaults to deck_key
  event_name      optional  rows with the same event_name + event_date share one tournament
  event_date      optional  YYYY-MM-DD; needed for ban-list matching and the time split
  event_tier      optional  world_championship, wcq_national, wcq_regional, ycs, regional, locals, online, other
  placement       optional  text, e.g. "Top 8"
  placement_rank  optional  number: 1, 2, 4, 8 ...
  archetype_label optional  archetype as the source names it
  format          optional  tcg (default), ocg, goat, master_duel, genesys
  section         required  main, extra or side
  card_id         one of    passcode (alternate-artwork passcodes are resolved)
  card_name       these two English name (typos are fuzzy-matched and logged)
  quantity        required  1-3
  deck_url        optional  where the list was taken from

Usage:
  python etl/load_decks.py decks.csv --source "Konami YCS decklists" --origin tournament --verified
  python etl/load_decks.py --ydk path/to/folder --source "Hugging Face yugioh-decks" --origin community
Options:
  --keep-partial   load a deck even if some cards cannot be identified (those cards are left out)
  --min-score N    fuzzy-match threshold for card names (default 92)
"""
import argparse
import csv
import datetime as dt
import pathlib
import re
import sys
from collections import defaultdict

from rapidfuzz import fuzz, process

from common import connect, finish_run, land_raw, log_issue, require_source, sha256, start_run

TIERS = {"world_championship", "wcq_national", "wcq_regional", "ycs", "regional", "locals", "online", "other"}
FORMATS = {"tcg", "ocg", "goat", "master_duel", "genesys", "other"}


def norm(name):
    """Lower-case and drop punctuation/quotes, so '"A Case for K9"' and 'a case for k-9' compare equal."""
    return re.sub(r"[^a-z0-9]+", " ", name.lower()).strip()


def slug(s):
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")[:120]


def read_csv(path):
    decks = defaultdict(list)
    with open(path, newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            r = {k.strip(): (v or "").strip() for k, v in r.items() if k}
            if r.get("deck_key"):
                decks[r["deck_key"]].append(r)
    return decks


def read_ydk(folder):
    """Each .ydk file is one deck: #main, #extra and !side sections of passcodes, one per line."""
    decks = {}
    for p in sorted(pathlib.Path(folder).glob("*.ydk")):
        section, rows = None, []
        for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
            line = line.strip()
            low = line.lower()
            if low.startswith("#main"):
                section = "main"
            elif low.startswith("#extra"):
                section = "extra"
            elif low.startswith("!side"):
                section = "side"
            elif line.isdigit() and section:
                rows.append({"deck_key": p.stem, "deck_name": p.stem, "section": section,
                             "card_id": line, "quantity": "1"})
        decks[p.stem] = rows
    return decks


class Resolver:
    """Card id or name -> canonical card_id."""

    def __init__(self, conn):
        self.ids = {cid: ph for cid, ph in conn.execute("SELECT card_id, is_placeholder FROM cards")}
        self.alias = dict(conn.execute("SELECT image_id, card_id FROM card_images WHERE image_id <> card_id"))
        self.names = {}
        for cid, n in conn.execute("SELECT card_id, name FROM cards WHERE NOT is_placeholder"):
            self.names.setdefault(norm(n), cid)
        self.name_list = list(self.names)

    def resolve(self, card_id, card_name, min_score):
        """Returns (card_id, note) where note describes a correction, or (None, reason)."""
        if card_id.isdigit():
            cid = int(card_id)
            if cid in self.ids:
                return cid, None
            if cid in self.alias:          # alternate artwork: normal, not an issue
                return self.alias[cid], None
        if card_name:
            key = norm(card_name)
            if key in self.names:
                return self.names[key], (f"id {card_id} unknown, matched by name" if card_id else None)
            match = process.extractOne(key, self.name_list, scorer=fuzz.WRatio, score_cutoff=min_score)
            if match:
                return self.names[match[0]], f"fuzzy name match '{card_name}' -> '{match[0]}' ({match[1]:.0f})"
        return None, f"unknown card (id={card_id or '-'}, name={card_name or '-'})"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("csv_file", nargs="?")
    ap.add_argument("--ydk", help="folder of .ydk files instead of a CSV")
    ap.add_argument("--source", required=True, help="data_sources.name of where these decks come from")
    ap.add_argument("--origin", choices=["tournament", "community"], required=True)
    ap.add_argument("--verified", action="store_true",
                    help="placements are official or confirmed results (only with --origin tournament)")
    ap.add_argument("--keep-partial", action="store_true")
    ap.add_argument("--min-score", type=float, default=92)
    ap.add_argument("--allow-pending", action="store_true", help="local testing only: ignore the terms review")
    args = ap.parse_args()
    if bool(args.csv_file) == bool(args.ydk):
        ap.error("give either a CSV file or --ydk FOLDER")
    if args.verified and args.origin != "tournament":
        ap.error("--verified needs --origin tournament")

    conn = connect()
    source_id = require_source(conn, args.source, args.allow_pending)
    decks = read_ydk(args.ydk) if args.ydk else read_csv(args.csv_file)
    run_id = start_run(conn, source_id, "decks_import")
    res = Resolver(conn)
    if not res.ids:
        sys.exit("The cards table is empty: run etl/load_cards.py first.")
    banlists = list(conn.execute("SELECT banlist_id, format::text, effective_date FROM banlists ORDER BY effective_date"))

    loaded = skipped = unchanged = 0
    loaded_ids = []
    for key, rows in decks.items():
        raw_id = land_raw(conn, run_id, "deck", key, rows)
        head = rows[0] if rows else {}
        problems, counts = [], defaultdict(int)
        for r in rows:
            section = (r.get("section") or "").lower()
            if section not in ("main", "extra", "side"):
                problems.append(f"bad section {r.get('section')!r}")
                continue
            cid, note = res.resolve(r.get("card_id", ""), r.get("card_name", ""), args.min_score)
            if cid is None:
                log_issue(conn, run_id, "deck", key, "unknown_card", "error" if not args.keep_partial else "warning",
                          {"row": r, "problem": note}, raw_id)
                problems.append(note)
                continue
            if note:
                log_issue(conn, run_id, "deck", key, "ambiguous_card_name" if "fuzzy" in note else "unknown_card",
                          "info", {"row": r, "resolved_to": cid, "note": note}, raw_id)
            if res.ids.get(cid):
                log_issue(conn, run_id, "deck", key, "placeholder_card", "info", {"row": r}, raw_id)
            try:
                counts[(section, cid)] += int(r.get("quantity") or 1)
            except ValueError:
                problems.append(f"bad quantity {r.get('quantity')!r}")

        bad_qty = {k: q for k, q in counts.items() if not 1 <= q <= 3}
        if bad_qty:
            log_issue(conn, run_id, "deck", key, "invalid_copy_count", "error",
                      {"lines": {f"{s}:{c}": q for (s, c), q in bad_qty.items()}}, raw_id)
        unknown_only = all(p.startswith("unknown card") for p in problems)
        if not counts or bad_qty or (problems and not (args.keep_partial and unknown_only)):
            skipped += 1
            conn.commit()
            continue

        fmt = (head.get("format") or "tcg").lower()
        fmt = fmt if fmt in FORMATS else "other"
        try:
            event_date = dt.date.fromisoformat(head["event_date"]) if head.get("event_date") else None
        except ValueError:
            event_date = None
            log_issue(conn, run_id, "deck", key, "missing_field", "warning",
                      {"problem": f"bad event_date {head.get('event_date')!r}"}, raw_id)
        banlist_id = None
        if event_date:
            for bid, bfmt, eff in banlists:
                if bfmt == fmt and eff <= event_date:
                    banlist_id = bid
            if banlist_id is None:
                log_issue(conn, run_id, "deck", key, "banlist_conflict", "warning",
                          {"problem": f"no {fmt} ban list on or before {event_date}; copies checked against 3"}, raw_id)

        tournament_id = None
        if head.get("event_name") and not event_date:
            log_issue(conn, run_id, "deck", key, "missing_field", "warning",
                      {"problem": f"event '{head['event_name']}' has no event_date; deck loaded without a tournament"},
                      raw_id)
        if head.get("event_name") and event_date:
            tier = head.get("event_tier", "").lower()
            tournament_id = conn.execute(
                "INSERT INTO tournaments (source_id, external_id, name, tier, format, banlist_id, start_date, "
                "ingestion_run_id) VALUES (%s, %s, %s, %s, %s, %s, %s, %s) "
                "ON CONFLICT (source_id, external_id) DO UPDATE SET name = EXCLUDED.name RETURNING tournament_id",
                (source_id, slug(f"{head['event_name']} {event_date or ''}"), head["event_name"],
                 tier if tier in TIERS else "other", fmt, banlist_id, event_date, run_id),
            ).fetchone()[0]

        content_hash = sha256("|".join(f"{s}:{c}:{q}" for (s, c), q in sorted(counts.items())))
        existing = conn.execute("SELECT deck_id, content_hash FROM decks WHERE source_id = %s AND external_id = %s",
                                (source_id, key)).fetchone()
        if existing and existing[1] == content_hash:
            unchanged += 1
            continue
        dup = conn.execute(
            "SELECT deck_id FROM decks WHERE content_hash = %s AND tournament_id IS NOT DISTINCT FROM %s "
            "AND origin IN ('tournament','community') AND NOT (source_id = %s AND external_id = %s)",
            (content_hash, tournament_id, source_id, key)).fetchone()
        if dup:
            log_issue(conn, run_id, "deck", key, "duplicate_deck", "warning",
                      {"same_list_as_deck_id": dup[0]}, raw_id)
            skipped += 1
            conn.commit()
            continue

        values = dict(origin=args.origin, source_id=source_id, external_id=key, tournament_id=tournament_id,
                      name=head.get("deck_name") or key, label=head.get("archetype_label") or None,
                      placement=head.get("placement") or None,
                      rank=int(head["placement_rank"]) if head.get("placement_rank", "").isdigit() else None,
                      fmt=fmt, banlist_id=banlist_id, event_date=event_date, verified=args.verified,
                      content_hash=content_hash, run_id=run_id)
        if existing:
            deck_id = existing[0]
            conn.execute(
                "UPDATE decks SET tournament_id=%(tournament_id)s, name=%(name)s, source_archetype_label=%(label)s, "
                "placement=%(placement)s, placement_rank=%(rank)s, format=%(fmt)s, banlist_id=%(banlist_id)s, "
                "event_date=%(event_date)s, results_verified=%(verified)s, content_hash=%(content_hash)s, "
                "ingestion_run_id=%(run_id)s, updated_at=now() WHERE deck_id=" + str(deck_id), values)
            conn.execute("DELETE FROM deck_cards WHERE deck_id = %s", (deck_id,))
        else:
            deck_id = conn.execute(
                "INSERT INTO decks (origin, source_id, external_id, tournament_id, name, source_archetype_label, "
                "placement, placement_rank, format, banlist_id, event_date, results_verified, content_hash, "
                "ingestion_run_id) VALUES (%(origin)s, %(source_id)s, %(external_id)s, %(tournament_id)s, %(name)s, "
                "%(label)s, %(placement)s, %(rank)s, %(fmt)s, %(banlist_id)s, %(event_date)s, %(verified)s, "
                "%(content_hash)s, %(run_id)s) RETURNING deck_id", values).fetchone()[0]
        with conn.cursor() as cur:
            cur.executemany("INSERT INTO deck_cards (deck_id, card_id, section, quantity) VALUES (%s, %s, %s, %s)",
                            [(deck_id, c, s, q) for (s, c), q in counts.items()])
        conn.commit()
        loaded += 1
        loaded_ids.append(deck_id)

    finish_run(conn, run_id, "succeeded", len(decks), loaded, skipped)
    print(f"Run {run_id}: {len(decks)} decks read, {loaded} loaded, {unchanged} unchanged, {skipped} skipped.")
    if loaded_ids:
        legal, partial, viol = conn.execute(
            "SELECT count(*) FILTER (WHERE is_legal), count(*) FILTER (WHERE NOT is_legal AND is_valid_partial), "
            "count(*) FILTER (WHERE copy_violations + section_violations > 0) "
            "FROM v_deck_legality WHERE deck_id = ANY(%s)", (loaded_ids,)).fetchone()
        print(f"Legality of the loaded decks: {legal} legal, {partial} valid but incomplete, {viol} breaking a rule.")
    issues = conn.execute(
        "SELECT issue_type, severity, count(*) FROM data_quality_issues WHERE ingestion_run_id = %s "
        "GROUP BY 1, 2 ORDER BY 3 DESC", (run_id,)).fetchall()
    for t, sev, n in issues:
        print(f"  {n:>5}  {sev:<7} {t}")


if __name__ == "__main__":
    sys.exit(main())
