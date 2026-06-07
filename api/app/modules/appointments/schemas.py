from datetime import datetime
from typing import Optional

from pydantic import BaseModel


class AppointmentCreate(BaseModel):
    patient_id: int
    provider_id: int
    clinic_id: int
    service_id: int
    starts_at: datetime
    booking_source: str = "MANUAL"


class AppointmentOut(BaseModel):
    id: int
    patient_id: int
    provider_id: int
    clinic_id: int
    service_id: int
    starts_at: datetime
    ends_at: datetime
    status: str
    booking_source: str
    created_at: datetime

    class Config:
        from_attributes = True


class AppointmentStatusHistoryOut(BaseModel):
    id: int
    appointment_id: int
    from_status: Optional[str]
    to_status: str
    actor_type: str
    reason: Optional[str]
    created_at: datetime

    class Config:
        from_attributes = True
