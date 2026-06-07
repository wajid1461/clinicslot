from datetime import timedelta
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Query, status
from prometheus_client import Counter
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from api.app.db.dependencies import get_db
from api.app.modules.appointments.schemas import AppointmentCreate, AppointmentOut, AppointmentStatusHistoryOut
from api.app.modules.catalog.models import (
    Appointment,
    AppointmentStatusHistory,
    Clinic,
    Patient,
    Provider,
    ProviderWorkingHour,
    Service,
)

router = APIRouter(prefix="/appointments", tags=["appointments"])

APPOINTMENTS_TOTAL = Counter("clinicslot_appointments_total", "Appointment operations by result", ["operation", "result"])


def overlaps(a_start, a_end, b_start, b_end):
    return a_start < b_end and b_start < a_end


def validate_bookable_slot(db, patient_id, provider_id, clinic_id, service_id, starts_at):
    patient = db.get(Patient, patient_id)
    provider = db.get(Provider, provider_id)
    clinic = db.get(Clinic, clinic_id)
    service = db.get(Service, service_id)

    if not patient or not patient.active:
        raise HTTPException(status_code=404, detail="Active patient not found")
    if not provider or not provider.active:
        raise HTTPException(status_code=404, detail="Active provider not found")
    if not clinic or not clinic.active:
        raise HTTPException(status_code=404, detail="Active clinic not found")
    if not service or not service.active:
        raise HTTPException(status_code=404, detail="Active service not found")
    if provider.clinic_id != clinic.id:
        raise HTTPException(status_code=400, detail="Provider does not belong to clinic")
    if provider.specialty_id != service.specialty_id:
        raise HTTPException(status_code=400, detail="Provider specialty does not match service")

    ends_at = starts_at + timedelta(minutes=service.duration_minutes)
    if starts_at >= ends_at:
        raise HTTPException(status_code=400, detail="Invalid appointment time")

    wh = db.scalars(
        select(ProviderWorkingHour)
        .where(ProviderWorkingHour.provider_id == provider.id)
        .where(ProviderWorkingHour.day_of_week == starts_at.date().isoweekday())
        .where(ProviderWorkingHour.active.is_(True))
    ).all()
    inside_hours = any(
        starts_at.time() >= row.start_time and ends_at.time() <= row.end_time
        for row in wh
    )
    if not inside_hours:
        raise HTTPException(status_code=400, detail="Slot is outside provider working hours")

    conflicts = db.scalars(
        select(Appointment)
        .where(Appointment.provider_id == provider.id)
        .where(Appointment.status == "CONFIRMED")
        .where(Appointment.starts_at < ends_at)
        .where(Appointment.ends_at > starts_at)
    ).all()
    if conflicts:
        raise HTTPException(status_code=409, detail="Appointment slot overlaps an existing booking")

    return patient, provider, clinic, service, ends_at


@router.post("", response_model=AppointmentOut, status_code=status.HTTP_201_CREATED)
def create_appointment(payload: AppointmentCreate, db: Session = Depends(get_db)):
    _, provider, clinic, service, ends_at = validate_bookable_slot(
        db, payload.patient_id, payload.provider_id, payload.clinic_id, payload.service_id, payload.starts_at
    )
    appointment = Appointment(
        patient_id=payload.patient_id,
        provider_id=provider.id,
        clinic_id=clinic.id,
        service_id=service.id,
        starts_at=payload.starts_at,
        ends_at=ends_at,
        status="CONFIRMED",
        booking_source=payload.booking_source,
    )
    db.add(appointment)
    try:
        db.flush()
        db.add(AppointmentStatusHistory(appointment_id=appointment.id, from_status=None, to_status="CONFIRMED", actor_type="PATIENT", reason="Direct booking"))
        db.commit()
        db.refresh(appointment)
        APPOINTMENTS_TOTAL.labels(operation="create", result="confirmed").inc()
        return appointment
    except IntegrityError:
        db.rollback()
        APPOINTMENTS_TOTAL.labels(operation="create", result="conflict").inc()
        raise HTTPException(status_code=409, detail="Appointment slot is already booked")


@router.get("", response_model=list[AppointmentOut])
def list_appointments(
    patient_id: Optional[int] = Query(default=None),
    provider_id: Optional[int] = Query(default=None),
    status_filter: Optional[str] = Query(default=None, alias="status"),
    db: Session = Depends(get_db),
):
    query = select(Appointment).order_by(Appointment.starts_at)
    if patient_id is not None:
        query = query.where(Appointment.patient_id == patient_id)
    if provider_id is not None:
        query = query.where(Appointment.provider_id == provider_id)
    if status_filter is not None:
        query = query.where(Appointment.status == status_filter)
    return db.scalars(query).all()


@router.get("/{appointment_id}", response_model=AppointmentOut)
def get_appointment(appointment_id: int, db: Session = Depends(get_db)):
    appointment = db.get(Appointment, appointment_id)
    if not appointment:
        raise HTTPException(status_code=404, detail="Appointment not found")
    return appointment


@router.get("/{appointment_id}/history", response_model=list[AppointmentStatusHistoryOut])
def get_appointment_history(appointment_id: int, db: Session = Depends(get_db)):
    return db.scalars(
        select(AppointmentStatusHistory)
        .where(AppointmentStatusHistory.appointment_id == appointment_id)
        .order_by(AppointmentStatusHistory.created_at)
    ).all()


def transition_appointment(appointment_id: int, new_status: str, actor_type: str, reason: str, db: Session):
    appointment = db.get(Appointment, appointment_id)
    if not appointment:
        raise HTTPException(status_code=404, detail="Appointment not found")
    if appointment.status != "CONFIRMED":
        raise HTTPException(status_code=400, detail="Only confirmed appointments can be updated")
    previous = appointment.status
    appointment.status = new_status
    db.add(AppointmentStatusHistory(appointment_id=appointment.id, from_status=previous, to_status=new_status, actor_type=actor_type, reason=reason))
    db.commit()
    db.refresh(appointment)
    APPOINTMENTS_TOTAL.labels(operation=new_status.lower(), result="ok").inc()
    return appointment


@router.patch("/{appointment_id}/cancel", response_model=AppointmentOut)
def cancel_appointment(appointment_id: int, db: Session = Depends(get_db)):
    return transition_appointment(appointment_id, "CANCELLED", "PATIENT", "Manual cancellation", db)


@router.patch("/{appointment_id}/complete", response_model=AppointmentOut)
def complete_appointment(appointment_id: int, db: Session = Depends(get_db)):
    return transition_appointment(appointment_id, "COMPLETED", "PROVIDER", "Marked completed", db)


@router.patch("/{appointment_id}/no-show", response_model=AppointmentOut)
def mark_no_show(appointment_id: int, db: Session = Depends(get_db)):
    return transition_appointment(appointment_id, "NO_SHOW", "PROVIDER", "Marked no-show", db)
