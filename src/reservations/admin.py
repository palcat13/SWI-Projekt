from django.contrib import admin
from django.http import HttpRequest

from .models import Companion, Reservation


@admin.register(Companion)
class CompanionAdmin(admin.ModelAdmin):
    list_display = ("display_name", "user", "is_active", "requires_approval", "created_at")


@admin.register(Reservation)
class ReservationAdmin(admin.ModelAdmin):
    list_display = (
        "id",
        "companion",
        "customer",
        "start_at",
        "end_at",
        "status",
        "approval_deadline",
    )
    list_filter = ("status",)

    def has_add_permission(self, request: HttpRequest) -> bool:
        return False

    def has_change_permission(self, request: HttpRequest, obj: Reservation | None = None) -> bool:
        return False

    def has_delete_permission(self, request: HttpRequest, obj: Reservation | None = None) -> bool:
        return False
