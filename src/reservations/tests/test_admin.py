from datetime import datetime, timedelta

import pytest
from django.db import connection
from django.urls import reverse
from django.utils import timezone

from reservations.models import Companion, Reservation, ReservationStatus


def stored_row(reservation: Reservation) -> tuple | None:
    with connection.cursor() as cursor:
        cursor.execute(
            "SELECT status, companion_id, start_at, end_at FROM reservations_reservation WHERE id = %s",
            [reservation.id.hex],
        )
        return cursor.fetchone()


def overlapping_confirmed_pairs() -> int:
    with connection.cursor() as cursor:
        cursor.execute(
            """
            SELECT COUNT(*) FROM reservations_reservation a
            JOIN reservations_reservation b ON a.companion_id = b.companion_id AND a.id < b.id
            WHERE a.status = 'CONFIRMED' AND b.status = 'CONFIRMED'
              AND a.start_at < b.end_at AND b.start_at < a.end_at
            """
        )
        return cursor.fetchone()[0]


def split(moment: datetime, name: str) -> dict[str, str]:
    return {f"{name}_0": moment.strftime("%Y-%m-%d"), f"{name}_1": moment.strftime("%H:%M:%S")}


def form_data(companion: Companion, customer_id: int, start: datetime, status: str) -> dict[str, str]:
    return {
        "companion": str(companion.pk),
        "customer": str(customer_id),
        **split(start, "start_at"),
        **split(start + timedelta(hours=1), "end_at"),
        "activity": "DINNER",
        "status": status,
        "approval_requested_at_0": "",
        "approval_requested_at_1": "",
        "approval_deadline_0": "",
        "approval_deadline_1": "",
        "decided_by": "",
    }


@pytest.fixture
def slot() -> datetime:
    return (timezone.now() + timedelta(days=7)).replace(minute=0, second=0, microsecond=0)


@pytest.fixture
def confirmed(companion, make_reservation, slot):
    return make_reservation(companion, start_at=slot, hours=1, status=ReservationStatus.CONFIRMED)


@pytest.mark.django_db
def test_admin_can_still_view_reservations(admin_client, confirmed):
    changelist = admin_client.get(reverse("admin:reservations_reservation_changelist"))
    detail = admin_client.get(reverse("admin:reservations_reservation_change", args=[confirmed.pk]))

    assert changelist.status_code == 200
    assert detail.status_code == 200


@pytest.mark.django_db
def test_admin_cannot_confirm_an_overlapping_reservation(
    admin_client, companion, customer, confirmed, make_reservation, slot
):
    draft = make_reservation(companion, start_at=slot + timedelta(minutes=30), hours=1)
    data = form_data(companion, customer.pk, slot + timedelta(minutes=30), ReservationStatus.CONFIRMED)

    response = admin_client.post(
        reverse("admin:reservations_reservation_change", args=[draft.pk]), data
    )

    assert stored_row(draft)[0] == ReservationStatus.DRAFT
    assert overlapping_confirmed_pairs() == 0
    assert response.status_code == 403


@pytest.mark.django_db
def test_admin_cannot_add_a_reservation(admin_client, companion, customer, confirmed, slot):
    data = form_data(companion, customer.pk, slot, ReservationStatus.CONFIRMED)

    response = admin_client.post(reverse("admin:reservations_reservation_add"), data)

    assert Reservation.objects.count() == 1
    assert overlapping_confirmed_pairs() == 0
    assert response.status_code == 403


@pytest.mark.django_db
def test_admin_cannot_delete_a_reservation(admin_client, confirmed):
    response = admin_client.post(
        reverse("admin:reservations_reservation_delete", args=[confirmed.pk]), {"post": "yes"}
    )

    assert stored_row(confirmed) is not None
    assert response.status_code == 403


@pytest.mark.django_db
def test_admin_can_still_manage_companion_profiles(admin_client, companion):
    data = {
        "user": str(companion.user_id),
        "display_name": companion.display_name,
        "bio": "",
        "requires_approval": "on",
    }

    response = admin_client.post(
        reverse("admin:reservations_companion_change", args=[companion.pk]), data
    )

    companion.refresh_from_db()
    assert response.status_code == 302
    assert companion.is_active is False
    assert companion.requires_approval is True
