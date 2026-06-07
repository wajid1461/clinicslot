from typing import Optional

from pydantic import BaseModel


class ClinicOut(BaseModel):
    id: int
    name: str
    address: str
    timezone: str
    active: bool

    class Config:
        from_attributes = True


class SpecialtyOut(BaseModel):
    id: int
    name: str
    description: Optional[str] = None
    active: bool

    class Config:
        from_attributes = True


class ServiceOut(BaseModel):
    id: int
    specialty_id: int
    name: str
    duration_minutes: int
    active: bool

    class Config:
        from_attributes = True


class ProviderOut(BaseModel):
    id: int
    clinic_id: int
    specialty_id: int
    display_name: str
    email: str
    active: bool

    class Config:
        from_attributes = True
