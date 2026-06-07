from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session
from sqlalchemy import select
from api.app.db.dependencies import get_db
from api.app.modules.catalog.models import Clinic, Provider, Service, Specialty
from api.app.modules.auth.routes import oauth2_scheme, jwt, SECRET_KEY, ALGORITHM

router = APIRouter(prefix="/admin", tags=["admin"])

def get_current_admin(token: str = Depends(oauth2_scheme)):
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        if payload.get("role") != "ADMIN":
            raise HTTPException(status_code=403, detail="Not authorized")
        return payload
    except Exception:
        raise HTTPException(status_code=401, detail="Invalid token")

@router.post("/clinics")
def create_clinic(name: str, address: str, timezone: str, db: Session = Depends(get_db), _: dict = Depends(get_current_admin)):
    clinic = Clinic(name=name, address=address, timezone=timezone)
    db.add(clinic)
    db.commit()
    db.refresh(clinic)
    return clinic

@router.post("/providers")
def create_provider(display_name: str, email: str, clinic_id: int, specialty_id: int, db: Session = Depends(get_db), _: dict = Depends(get_current_admin)):
    provider = Provider(display_name=display_name, email=email, clinic_id=clinic_id, specialty_id=specialty_id)
    db.add(provider)
    db.commit()
    db.refresh(provider)
    return provider

@router.post("/services")
def create_service(name: str, duration_minutes: int, specialty_id: int, db: Session = Depends(get_db), _: dict = Depends(get_current_admin)):
    service = Service(name=name, duration_minutes=duration_minutes, specialty_id=specialty_id)
    db.add(service)
    db.commit()
    db.refresh(service)
    return service

