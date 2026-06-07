from datetime import time

from sqlalchemy import select
from sqlalchemy.orm import Session

from api.app.db.session import SessionLocal
from api.app.modules.catalog.models import (
    Clinic,
    Patient,
    Provider,
    ProviderWorkingHour,
    Service,
    Specialty,
)


def get_or_create(session: Session, model, defaults=None, **filters):
    record = session.scalar(select(model).filter_by(**filters))
    if record:
        return record

    data = dict(filters)
    if defaults:
        data.update(defaults)

    record = model(**data)
    session.add(record)
    session.flush()
    return record


def main():
    session = SessionLocal()

    try:
        clinic = get_or_create(
            session,
            Clinic,
            name="ClinicSlot Central",
            defaults={
                "address": "MG Road, Bengaluru",
                "timezone": "Asia/Kolkata",
                "active": True,
            },
        )

        specialties = {
            "General Medicine": "Routine consultations and primary care.",
            "Dental": "Dental checkups and procedures.",
            "Dermatology": "Skin and hair consultations.",
            "Pediatrics": "Child healthcare consultations.",
            "Physiotherapy": "Rehabilitation and movement therapy.",
            "Nutrition": "Diet and lifestyle counseling.",
            "Mental Wellness": "Counseling and wellness sessions.",
            "Orthopedics": "Bone, joint, and muscle consultations.",
        }

        specialty_records = {}
        for name, description in specialties.items():
            specialty_records[name] = get_or_create(
                session,
                Specialty,
                name=name,
                defaults={"description": description, "active": True},
            )

        services = [
            ("General Medicine", "General Consultation", 30),
            ("General Medicine", "Follow-up Consultation", 15),
            ("Dental", "Dental Checkup", 30),
            ("Dental", "Dental Cleaning", 45),
            ("Dermatology", "Skin Consultation", 30),
            ("Pediatrics", "Child Consultation", 30),
            ("Physiotherapy", "Physiotherapy Session", 45),
            ("Nutrition", "Nutrition Counseling", 30),
            ("Mental Wellness", "Wellness Counseling", 45),
            ("Orthopedics", "Orthopedic Consultation", 30),
        ]

        for specialty_name, service_name, duration in services:
            get_or_create(
                session,
                Service,
                specialty_id=specialty_records[specialty_name].id,
                name=service_name,
                defaults={"duration_minutes": duration, "active": True},
            )

        providers = [
            ("Dr. Asha Menon", "asha.menon@clinicslot.test", "General Medicine"),
            ("Dr. Rohit Sharma", "rohit.sharma@clinicslot.test", "Dental"),
            ("Dr. Kavya Rao", "kavya.rao@clinicslot.test", "Dermatology"),
            ("Dr. Imran Khan", "imran.khan@clinicslot.test", "Pediatrics"),
            ("Dr. Meera Iyer", "meera.iyer@clinicslot.test", "Physiotherapy"),
            ("Dr. Neha Kapoor", "neha.kapoor@clinicslot.test", "Nutrition"),
        ]

        provider_records = []
        for display_name, email, specialty_name in providers:
            provider = get_or_create(
                session,
                Provider,
                email=email,
                defaults={
                    "display_name": display_name,
                    "clinic_id": clinic.id,
                    "specialty_id": specialty_records[specialty_name].id,
                    "active": True,
                },
            )
            provider_records.append(provider)

        for provider in provider_records:
            for day in range(1, 6):  # Monday-Friday
                get_or_create(
                    session,
                    ProviderWorkingHour,
                    provider_id=provider.id,
                    day_of_week=day,
                    start_time=time(9, 0),
                    end_time=time(13, 0),
                    defaults={"active": True},
                )
                get_or_create(
                    session,
                    ProviderWorkingHour,
                    provider_id=provider.id,
                    day_of_week=day,
                    start_time=time(14, 0),
                    end_time=time(18, 0),
                    defaults={"active": True},
                )

        for idx in range(1, 21):
            get_or_create(
                session,
                Patient,
                email=f"patient{idx}@clinicslot.test",
                defaults={
                    "full_name": f"Test Patient {idx}",
                    "phone": f"900000{idx:04d}",
                    "source": "SEED",
                    "active": True,
                },
            )

        session.commit()
        print("Seed data created successfully.")

    except Exception:
        session.rollback()
        raise
    finally:
        session.close()


if __name__ == "__main__":
    main()
