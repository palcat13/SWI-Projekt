#!/usr/bin/env bash
set -euo pipefail

REV="${1:?usage: PY=/path/to/python scripts/sandbox.sh REV DIR  (exports REV into DIR with its own SQLite DB and seed data)}"
DIR="${2:?usage: PY=/path/to/python scripts/sandbox.sh REV DIR}"
PY="${PY:-python3}"

mkdir -p "$DIR"
git archive "$REV" | tar -x -C "$DIR"
cd "$DIR/src"
"$PY" manage.py migrate -v 0

"$PY" manage.py shell -c "
from datetime import timedelta
from django.contrib.auth import get_user_model
from django.utils import timezone
from reservations import lifecycle
from reservations.models import Activity, Companion, Reservation

User = get_user_model()
customer = User.objects.create_user(username='test-customer')
alice_user = User.objects.create_user(username='companion-alice')
bea_user = User.objects.create_user(username='companion-bea')
alice = Companion.objects.create(user=alice_user, display_name='Alice')
bea = Companion.objects.create(user=bea_user, display_name='Bea', requires_approval=True)

day = (timezone.now() + timedelta(days=7)).replace(hour=0, minute=0, second=0, microsecond=0)
seed = Reservation.objects.create(
    companion=alice, customer=customer, activity=Activity.WALK,
    start_at=day + timedelta(hours=14), end_at=day + timedelta(hours=15),
)
lifecycle.confirm(seed, customer)

print(f'CUSTOMER_ID={customer.pk}')
print(f'ALICE_ID={alice.pk}')
print(f'ALICE_USER_ID={alice_user.pk}')
print(f'BEA_ID={bea.pk}')
print(f'BEA_USER_ID={bea_user.pk}')
print(f'SEED_ID={seed.pk}')
print(f'DAY={day.date().isoformat()}')
"
echo "DB=$DIR/src/db.sqlite3"
