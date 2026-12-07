#!/usr/bin/env bash
set -euo pipefail

PY="${PY:-python}"
REV="${REV:-HEAD}"

echo "== environment"
echo "commit $(git rev-parse --short "$REV^{commit}")"
"$PY" -I -c 'import platform, importlib.metadata as m
print("python", platform.python_version())
for name in ("django", "djangorestframework", "pytest", "pytest-django"):
    print(name, m.version(name))'

echo "== django system check"
(cd src && "$PY" manage.py check)

echo "== migrations match the models"
(cd src && "$PY" manage.py makemigrations --check --dry-run)

echo "== architecture rules (ADR-01)"
"$PY" scripts/check_architecture.py

echo "== unit, component and integration tests (one pytest process, shared test DB file)"
"$PY" -m pytest -q -p no:cacheprovider

echo "== system test cases over real HTTP with an independent read-back (C08 TC-C08-01/02)"
PY="$PY" ORACLE_PY="$PY" scripts/tc_c08.sh "$REV"

echo "== all checks passed"
