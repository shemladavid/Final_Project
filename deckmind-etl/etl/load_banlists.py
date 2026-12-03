"""Load a ban-list history CSV (David's task D5) into banlists / banlist_entries.

CSV columns (header required):
  format,effective_date,card_id,card_name,status
  - format: tcg (default if empty), ocg, goat, master_duel, genesys
  - effective_date: YYYY-MM-DD, first day the list applies
  - card_id or card_name: at least one (names are matched exactly, case-insensitive)
  - status: Forbidden / Limited / Semi-Limited  (also accepted: Banned, semi_limited)
Cards not listed on a date are Unlimited. Reloading a list date replaces its entries.

Usage:
  python etl/load_banlists.py banlists.csv --source "Konami Forbidden & Limited List"
"""
import argparse
import csv
import datetime as dt
import sys
from collections import defaultdict

from common import connect, finish_run, land_raw, log_issue, require_source, start_run

STATUS = {"forbidden": "forbidden", "banned": "forbidden", "limited": "limited",
          "semi-limited": "semi_limited", "semi_limited": "semi_limited", "semilimited": "semi_limited"}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("csv_file")
    ap.add_argument("--source", default="Konami Forbidden & Limited List")
    ap.add_argument("--allow-pending", action="store_true", help="local testing only: ignore the terms review")
    args = ap.parse_args()

    conn = connect()
    source_id = require_source(conn, args.source, args.allow_pending)
    run_id = start_run(conn, source_id, "banlist_import")
    names = {n.lower(): cid for cid, n in conn.execute("SELECT card_id, name FROM cards")}
    ids = {cid for (cid,) in conn.execute("SELECT card_id FROM cards")}

    lists = defaultdict(dict)   # (format, date) -> {card_id: status}
    fetched = rejected = 0
    with open(args.csv_file, newline="", encoding="utf-8-sig") as f:
        for line_no, r in enumerate(csv.DictReader(f), start=2):
            fetched += 1
            key = f"line {line_no}"
            fmt = (r.get("format") or "tcg").strip().lower()
            try:
                date = dt.date.fromisoformat((r.get("effective_date") or "").strip())
            except ValueError:
                log_issue(conn, run_id, "banlist", key, "missing_field", "error", {"row": r, "problem": "bad effective_date"})
                rejected += 1
                continue
            status = STATUS.get((r.get("status") or "").strip().lower())
            cid = None
            if (r.get("card_id") or "").strip().isdigit() and int(r["card_id"]) in ids:
                cid = int(r["card_id"])
            elif (r.get("card_name") or "").strip().lower() in names:
                cid = names[r["card_name"].strip().lower()]
            if status is None or cid is None:
                log_issue(conn, run_id, "banlist", key, "unknown_card" if cid is None else "schema_violation",
                          "error", {"row": r})
                rejected += 1
                continue
            lists[(fmt, date)][cid] = status

    upserted = 0
    for (fmt, date), entries in sorted(lists.items()):
        land_raw(conn, run_id, "banlist", f"{fmt}:{date}", {str(k): v for k, v in entries.items()})
        bid = conn.execute(
            "INSERT INTO banlists (format, effective_date, notes) VALUES (%s, %s, %s) "
            "ON CONFLICT (format, effective_date) DO UPDATE SET notes = EXCLUDED.notes RETURNING banlist_id",
            (fmt, date, f"Loaded from {args.csv_file}")).fetchone()[0]
        conn.execute("DELETE FROM banlist_entries WHERE banlist_id = %s", (bid,))
        with conn.cursor() as cur:
            cur.executemany("INSERT INTO banlist_entries (banlist_id, card_id, status) VALUES (%s, %s, %s)",
                            [(bid, cid, st) for cid, st in entries.items()])
        upserted += len(entries)
        print(f"  {fmt} {date}: {len(entries)} limited cards")
    conn.commit()
    finish_run(conn, run_id, "succeeded", fetched, upserted, rejected)
    print(f"Run {run_id}: {len(lists)} ban lists, {upserted} entries, {rejected} rows rejected.")


if __name__ == "__main__":
    sys.exit(main())
