import json
from datetime import timedelta
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, status
from prometheus_client import Counter
from redis import Redis
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from api.app.core.config import settings
from api.app.db.dependencies import get_db
from api.app.modules.appointments.routes import validate_bookable_slot
from api.app.modules.booking.schemas import AppointmentConfirm, AppointmentConfirmOut, HoldDetails, SlotHoldCreate, SlotHoldOut
from api.app.modules.catalog.models import Appointment, AppointmentStatusHistory

router = APIRouter(tags=["booking"])
HOLD_TTL_SECONDS = 300

SLOT_HOLDS_TOTAL = Counter("clinicslot_slot_holds_total", "Total slot hold attempts by result", ["result"])
APPOINTMENT_CONFIRMATIONS_TOTAL = Counter("clinicslot_appointment_confirmations_total", "Total appointment confirmation attempts by result", ["result"])


def get_redis() -> Redis:
    return Redis.from_url(settings.redis_url, decode_responses=True)


def slot_key(provider_id: int, starts_at, ends_at) -> str:
    return "slot_hold:{}:{}:{}".format(provider_id, starts_at.isoformat(), ends_at.isoformat())


def hold_key(hold_id: str) -> str:
    return "hold:{}".format(hold_id)


@router.post("/slot-holds", response_model=SlotHoldOut, status_code=status.HTTP_201_CREATED)
def create_slot_hold(payload: SlotHoldCreate, db: Session = Depends(get_db)):
    _, provider, clinic, service, ends_at = validate_bookable_slot(
        db, payload.patient_id, payload.provider_id, payload.clinic_id, payload.service_id, payload.starts_at
    )
    redis = get_redis()
    hold_id = str(uuid4())
    slot = slot_key(provider.id, payload.starts_at, ends_at)
    hold = hold_key(hold_id)
    acquired = redis.set(slot, hold_id, nx=True, ex=HOLD_TTL_SECONDS)
    if not acquired:
        SLOT_HOLDS_TOTAL.labels(result="temporarily_held").inc()
        raise HTTPException(status_code=409, detail="Appointment slot is temporarily held")
    redis.set(
        hold,
        json.dumps({
            "hold_id": hold_id,
            "patient_id": payload.patient_id,
            "provider_id": provider.id,
            "clinic_id": clinic.id,
            "service_id": service.id,
            "starts_at": payload.starts_at.isoformat(),
            "ends_at": ends_at.isoformat(),
        }),
        ex=HOLD_TTL_SECONDS,
    )
    SLOT_HOLDS_TOTAL.labels(result="created").inc()
    return SlotHoldOut(
        hold_id=hold_id,
        patient_id=payload.patient_id,
        provider_id=provider.id,
        clinic_id=clinic.id,
        service_id=service.id,
        starts_at=payload.starts_at,
        ends_at=ends_at,
        expires_in_seconds=HOLD_TTL_SECONDS,
    )


@router.post("/appointments/confirm", response_model=AppointmentConfirmOut)
def confirm_appointment(payload: AppointmentConfirm, db: Session = Depends(get_db)):
    redis = get_redis()
    raw_hold = redis.get(hold_key(payload.hold_id))
    if not raw_hold:
        APPOINTMENT_CONFIRMATIONS_TOTAL.labels(result="hold_missing_or_expired").inc()
        raise HTTPException(status_code=404, detail="Slot hold not found or expired")

    details = HoldDetails(**json.loads(raw_hold))
    appointment = Appointment(
        patient_id=details.patient_id,
        provider_id=details.provider_id,
        clinic_id=details.clinic_id,
        service_id=details.service_id,
        starts_at=details.starts_at,
        ends_at=details.ends_at,
        status="CONFIRMED",
        booking_source=payload.booking_source,
    )
    db.add(appointment)
    try:
        db.flush()
        db.add(AppointmentStatusHistory(appointment_id=appointment.id, from_status=None, to_status="CONFIRMED", actor_type="PATIENT", reason="Confirmed from Redis slot hold"))
        db.commit()
        db.refresh(appointment)
    except IntegrityError:
        db.rollback()
        APPOINTMENT_CONFIRMATIONS_TOTAL.labels(result="already_booked").inc()
        raise HTTPException(status_code=409, detail="Appointment slot is already booked")

    redis.delete(hold_key(payload.hold_id))
    redis.delete(slot_key(details.provider_id, details.starts_at, details.ends_at))
    APPOINTMENT_CONFIRMATIONS_TOTAL.labels(result="confirmed").inc()
    return AppointmentConfirmOut(appointment_id=appointment.id, status=appointment.status, message="Appointment confirmed")
