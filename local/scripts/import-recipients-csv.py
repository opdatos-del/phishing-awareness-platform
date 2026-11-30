"""Carga destinatarios desde un CSV de Google Workspace a Phishing Club.

Uso:
    python local/scripts/import-recipients-csv.py <csv> --group "Nombre del grupo"

Columnas esperadas: First Name, Last Name, Email Address (el resto se ignora).
Es idempotente: reutiliza destinatarios existentes por email y el grupo por
nombre. No envía correo ni crea campañas.
"""

import argparse
import csv
import re
import sqlite3
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path

EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f") + "Z"


def pick(row: dict, *candidates: str) -> str:
    for key in row:
        normalized = key.split("[")[0].strip().lower()
        if normalized in candidates:
            return (row[key] or "").strip()
    return ""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("csv_path")
    parser.add_argument("--group", required=True)
    parser.add_argument("--database", default="data/db.sqlite3")
    args = parser.parse_args()

    csv_path = Path(args.csv_path)
    db_path = Path(args.database)
    if not csv_path.exists():
        print(f"No existe el CSV: {csv_path}", file=sys.stderr)
        return 1
    if not db_path.exists():
        print(f"No existe la base: {db_path}", file=sys.stderr)
        return 1

    with csv_path.open(encoding="utf-8-sig", newline="") as handle:
        rows = list(csv.DictReader(handle))

    parsed = []
    seen = set()
    invalid = 0
    duplicates = 0
    for row in rows:
        email = pick(row, "email address", "email").lower()
        if not EMAIL_RE.match(email):
            invalid += 1
            continue
        if email in seen:
            duplicates += 1
            continue
        seen.add(email)
        parsed.append(
            {
                "email": email,
                "first_name": pick(row, "first name"),
                "last_name": pick(row, "last name"),
            }
        )

    db = sqlite3.connect(db_path)
    db.execute("pragma busy_timeout=5000")
    now = utc_now()
    created_recipients = 0
    created_links = 0

    with db:
        group = db.execute(
            "select id from recipient_groups where name = ? and company_id is null",
            (args.group,),
        ).fetchone()
        if group:
            group_id = group[0]
        else:
            group_id = str(uuid.uuid4())
            db.execute(
                "insert into recipient_groups (id, created_at, updated_at, name, is_dynamic, filter_field, filter_value, company_id) "
                "values (?, ?, ?, ?, 0, '', '', null)",
                (group_id, now, now, args.group),
            )

        for item in parsed:
            existing = db.execute(
                "select id from recipients where email = ?", (item["email"],)
            ).fetchone()
            if existing:
                recipient_id = existing[0]
            else:
                recipient_id = str(uuid.uuid4())
                db.execute(
                    "insert into recipients (id, created_at, updated_at, email, first_name, last_name, company_id) "
                    "values (?, ?, ?, ?, ?, ?, null)",
                    (
                        recipient_id,
                        now,
                        now,
                        item["email"],
                        item["first_name"],
                        item["last_name"],
                    ),
                )
                created_recipients += 1

            link = db.execute(
                "select 1 from recipient_group_recipients where recipient_id = ? and recipient_group_id = ?",
                (recipient_id, group_id),
            ).fetchone()
            if not link:
                db.execute(
                    "insert into recipient_group_recipients (recipient_id, recipient_group_id) values (?, ?)",
                    (recipient_id, group_id),
                )
                created_links += 1

    total_group = db.execute(
        "select count(*) from recipient_group_recipients where recipient_group_id = ?",
        (group_id,),
    ).fetchone()[0]

    print(f"grupo: {args.group} ({group_id})")
    print(f"filas CSV: {len(rows)} | validas: {len(parsed)} | invalidas: {invalid} | duplicadas: {duplicates}")
    print(f"destinatarios nuevos: {created_recipients} | enlaces nuevos: {created_links}")
    print(f"total en el grupo: {total_group}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
