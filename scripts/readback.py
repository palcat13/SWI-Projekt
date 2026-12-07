#!/usr/bin/env python3
import argparse
import sqlite3
import sys

DESCRIPTION = (
    "Independent read-back of the stored reservation state straight from the SQLite file, "
    "using only the standard library (no Django, no application code). Run with python -I. "
    "Prints the reservations, checks each --expect ID=STATUS and, with --no-overlap, BR-02 on the "
    "stored data (no two CONFIRMED reservations of one companion overlap). Exit code 1 on any failure."
)

ROWS = """
SELECT id, companion_id, status, start_at, end_at
FROM reservations_reservation
ORDER BY start_at, id
"""

OVERLAPS = """
SELECT a.id, b.id, a.companion_id
FROM reservations_reservation a
JOIN reservations_reservation b
  ON a.companion_id = b.companion_id AND a.id < b.id
WHERE a.status = 'CONFIRMED' AND b.status = 'CONFIRMED'
  AND julianday(a.start_at) < julianday(b.end_at)
  AND julianday(b.start_at) < julianday(a.end_at)
"""


def stored_id(value: str) -> str:
    return value.replace("-", "").lower()


def parse_expectations(items: list[str]) -> dict[str, str]:
    expected = {}
    for item in items:
        reservation_id, _, status = item.partition("=")
        expected[stored_id(reservation_id)] = status
    return expected


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=DESCRIPTION)
    parser.add_argument("db")
    parser.add_argument("--expect", action="append", default=[], metavar="ID=STATUS")
    parser.add_argument("--no-overlap", action="store_true")
    args = parser.parse_args(argv)

    expected = parse_expectations(args.expect)
    connection = sqlite3.connect(f"file:{args.db}?mode=ro", uri=True)
    rows = {row[0]: row for row in connection.execute(ROWS)}
    failures = []

    for row_id, companion_id, status, start_at, end_at in rows.values():
        if expected and row_id not in expected:
            continue
        print(f"readback id={row_id} companion={companion_id} status={status} [{start_at}, {end_at})")

    for reservation_id, status in expected.items():
        actual = rows[reservation_id][2] if reservation_id in rows else "MISSING"
        if actual != status:
            failures.append(f"{reservation_id}: expected {status}, stored {actual}")

    if args.no_overlap:
        overlaps = connection.execute(OVERLAPS).fetchall()
        for first, second, companion_id in overlaps:
            failures.append(f"BR-02 broken: {first} and {second} (companion {companion_id}) overlap")
        print(f"readback BR-02 overlapping CONFIRMED pairs: {len(overlaps)}")

    connection.close()
    for failure in failures:
        print(f"readback FAIL {failure}")
    print("readback RESULT", "FAIL" if failures else "OK")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
