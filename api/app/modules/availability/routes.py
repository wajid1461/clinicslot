from datetime import date, datetime, timedelta
from typing import List

from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel
from redis import Redis
from sqlalchemy import select
from sqlalchemy.orm import Session

from api.app.core.config import settings
from api.app.db.dependencies import get_db
from api.app.modules.catalog.models import Appointment, Provider, ProviderWorkingHour, Service

router = APIRouter(tags=["availability"])


class SlotOut(BaseModel):
    provider_id: int
    provider_name: str
    service_id: int
    service_name: str
    starts_at: datetime
    ends_at: datetime


class AvailabilityOut(BaseModel):
    clinic_id: int
    service_id: int
    date: date
    slots: List[SlotOut]


def overlaps(a_start, a_end, b_start, b_end):
    return a_start < b_end and b_start < a_end


@router.get("/availability", response_model=AvailabilityOut)
def get_availability(
    clinic_id: int = Query(...),
    service_id: int = Query(...),
    target_date: date = Query(..., alias="date"),
    db: Session = Depends(get_db),
):
    service = db.get(Service, service_id)
    if not service or not service.active:
        return AvailabilityOut(clinic_id=clinic_id, service_id=service_id, date=target_date, slots=[])

    rows = db.execute(
        select(Provider, ProviderWorkingHour)
        .join(ProviderWorkingHour, ProviderWorkingHour.provider_id == Provider.id)
        .where(Provider.clinic_id == clinic_id)
        .where(Provider.specialty_id == service.specialty_id)
        .where(Provider.active.is_(True))
        .where(ProviderWorkingHour.day_of_week == target_date.isoweekday())
        .where(ProviderWorkingHour.active.is_(True))
        .order_by(Provider.display_name, ProviderWorkingHour.start_time)
    ).all()

    day_start = datetime.combine(target_date, datetime.min.time())
    day_end = day_start + timedelta(days=1)
    booked = db.scalars(
        select(Appointment)
        .where(Appointment.clinic_id == clinic_id)
        .where(Appointment.status == "CONFIRMED")
        .where(Appointment.starts_at < day_end)
        .where(Appointment.ends_at > day_start)
    ).all()

    redis = Redis.from_url(settings.redis_url, decode_responses=True)
    slots = []

    for provider, wh in rows:
        cursor = datetime.combine(target_date, wh.start_time)
        boundary = datetime.combine(target_date, wh.end_time)
        while cursor + timedelta(minutes=service.duration_minutes) <= boundary:
            slot_end = cursor + timedelta(minutes=service.duration_minutes)
            held_key = "slot_hold:{}:{}:{}".format(provider.id, cursor.isoformat(), slot_end.isoformat())
            is_booked = any(
                appt.provider_id == provider.id and overlaps(cursor, slot_end, appt.starts_at, appt.ends_at)
                for appt in booked
            )
            if not is_booked and not redis.exists(held_key):
                slots.append(
                    SlotOut(
                        provider_id=provider.id,
                        provider_name=provider.display_name,
                        service_id=service.id,
                        service_name=service.name,
                        starts_at=cursor,
                        ends_at=slot_end,
                    )
                )
            cursor = slot_end

    return AvailabilityOut(clinic_id=clinic_id, service_id=service_id, date=target_date, slots=slots)
