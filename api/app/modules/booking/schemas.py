from datetime import datetime
from typing import Optional

from pydantic import BaseModel


class SlotHoldCreate(BaseModel):
    patient_id: int
    provider_id: int
    clinic_id: int
    service_id: int
    starts_at: datetime


class SlotHoldOut(BaseModel):
    hold_id: str
    patient_id: int
    provider_id: int
    clinic_id: int
    service_id: int
    starts_at: datetime
    ends_at: datetime
    expires_in_seconds: int


class AppointmentConfirm(BaseModel):
    hold_id: str
    booking_source: str = "MANUAL"


class AppointmentConfirmOut(BaseModel):
    appointment_id: int
    status: str
    message: str


class HoldDetails(BaseModel):
    hold_id: str
    patient_id: int
    provider_id: int
    clinic_id: int
    service_id: int
    starts_at: datetime
    ends_at: datetime
    booking_source: Optional[str] = None
