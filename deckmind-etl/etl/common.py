"""Shared helpers for the DeckMind ETL scripts: connection, run logging, issues, source checks."""
import hashlib
import json
import os
import sys

import psycopg
from psycopg.types.json import Jsonb

DEFAULT_URL = "postgresql://deckmind:deckmind@localhost:5432/deckmind"


def connect():
    """Connect using DATABASE_URL (default: the docker-compose database)."""
    return psycopg.connect(os.environ.get("DATABASE_URL", DEFAULT_URL))


def sha256(obj) -> str:
    data = obj if isinstance(obj, (bytes, str)) else json.dumps(obj, sort_keys=True, ensure_ascii=False)
    if isinstance(data, str):
        data = data.encode("utf-8")
    return hashlib.sha256(data).hexdigest()


def require_source(conn, name: str, allow_pending: bool = False) -> int:
    """Return source_id. Refuse to load from a source whose terms are not approved,
    unless --allow-pending is given (for local testing only)."""
    row = conn.execute(
        "SELECT source_id, terms_status FROM data_sources WHERE name = %s", (name,)
    ).fetchone()
    if row is None:
        names = [r[0] for r in conn.execute("SELECT name FROM data_sources ORDER BY source_id")]
        sys.exit(f"Unknown source '{name}'. Known sources:\n  - " + "\n  - ".join(names) +
                 "\nAdd a new one with an INSERT INTO data_sources (see README).")
    source_id, status = row
    if status != "approved" and not allow_pending:
        sys.exit(
            f"Source '{name}' has terms_status = {status}. Load only approved sources.\n"
            "After the terms review, approve it with:\n"
            f"  UPDATE data_sources SET terms_status = 'approved', terms_reviewed_on = CURRENT_DATE,\n"
            f"         terms_notes = '<what the review allowed>', is_active = true WHERE name = '{name}';\n"
            "For a local test only, rerun with --allow-pending."
        )
    return source_id


def start_run(conn, source_id: int, job_name: str, source_version=None) -> int:
    run_id = conn.execute(
        "INSERT INTO ingestion_runs (source_id, job_name, status, source_version) "
        "VALUES (%s, %s, 'running', %s) RETURNING ingestion_run_id",
        (source_id, job_name, source_version),
    ).fetchone()[0]
    conn.commit()
    return run_id


def finish_run(conn, run_id: int, status: str, fetched=0, upserted=0, rejected=0, error=None):
    conn.execute(
        "UPDATE ingestion_runs SET status = %s, finished_at = now(), records_fetched = %s, "
        "records_upserted = %s, records_rejected = %s, error_message = %s WHERE ingestion_run_id = %s",
        (status, fetched, upserted, rejected, error, run_id),
    )
    conn.commit()


def land_raw(conn, run_id: int, entity_type: str, external_id, payload) -> int | None:
    """Store an untouched source record once per distinct content. Returns raw_id or None if unchanged."""
    row = conn.execute(
        "INSERT INTO raw_payloads (ingestion_run_id, entity_type, external_id, payload, checksum) "
        "VALUES (%s, %s, %s, %s, %s) ON CONFLICT (entity_type, external_id, checksum) DO NOTHING "
        "RETURNING raw_id",
        (run_id, entity_type, str(external_id), Jsonb(payload), sha256(payload)),
    ).fetchone()
    return row[0] if row else None


def log_issue(conn, run_id: int, entity_type: str, external_id, issue_type: str,
              severity: str = "warning", details: dict | None = None, raw_id=None):
    conn.execute(
        "INSERT INTO data_quality_issues (ingestion_run_id, raw_id, entity_type, external_id, "
        "issue_type, severity, details) VALUES (%s, %s, %s, %s, %s, %s, %s)",
        (run_id, raw_id, entity_type, None if external_id is None else str(external_id),
         issue_type, severity, Jsonb(details or {})),
    )
