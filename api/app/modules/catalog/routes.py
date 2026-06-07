from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from api.app.db.dependencies import get_db
from api.app.modules.catalog.models import Clinic, Provider, Service, Specialty
from api.app.modules.catalog.schemas import ClinicOut, ProviderOut, ServiceOut, SpecialtyOut


router = APIRouter(prefix="/catalog", tags=["catalog"])


@router.get("/clinics", response_model=list[ClinicOut])
def list_clinics(db: Session = Depends(get_db)):
    return db.scalars(select(Clinic).order_by(Clinic.name)).all()


@router.get("/specialties", response_model=list[SpecialtyOut])
def list_specialties(db: Session = Depends(get_db)):
    return db.scalars(select(Specialty).order_by(Specialty.name)).all()


@router.get("/services", response_model=list[ServiceOut])
def list_services(db: Session = Depends(get_db)):
    return db.scalars(select(Service).order_by(Service.name)).all()


@router.get("/providers", response_model=list[ProviderOut])
def list_providers(db: Session = Depends(get_db)):
    return db.scalars(select(Provider).order_by(Provider.display_name)).all()
