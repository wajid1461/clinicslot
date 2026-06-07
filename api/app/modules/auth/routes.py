from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer, OAuth2PasswordRequestForm
from jose import JWTError, jwt
from passlib.context import CryptContext
from sqlalchemy import text
from sqlalchemy.orm import Session
from datetime import datetime, timedelta
from pydantic import BaseModel, EmailStr

from api.app.db.dependencies import get_db
from api.app.modules.auth.models import User

router = APIRouter(prefix="/auth", tags=["auth"])

SECRET_KEY = "supersecretjwtkey"  # move to config later
ALGORITHM = "HS256"
ACCESS_TOKEN_EXPIRE_MINUTES = 60

pwd_context = CryptContext(schemes=["argon2","bcrypt"], deprecated="auto")

oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/auth/login")


class SignupRequest(BaseModel):
    email: EmailStr
    password: str
    role: Optional[str] = "PATIENT"
    patient_id: Optional[int] = None
    provider_id: Optional[int] = None



MAX_BCRYPT_BYTES = 72

def _truncate_for_bcrypt(s: str) -> str:
    b = s.encode("utf-8")
    if len(b) <= MAX_BCRYPT_BYTES:
        return s
    return b[:MAX_BCRYPT_BYTES].decode("utf-8", errors="ignore")

def verify_password(plain: str, hashed: str) -> bool:
    return pwd_context.verify(_truncate_for_bcrypt(plain), hashed)

def hash_password(password: str) -> str:
    return pwd_context.hash(_truncate_for_bcrypt(password))


def create_access_token(data: dict, expires_delta: Optional[timedelta] = None) -> str:
    to_encode = data.copy()
    expire = datetime.utcnow() + (expires_delta or timedelta(minutes=ACCESS_TOKEN_EXPIRE_MINUTES))
    to_encode.update({"exp": expire})
    return jwt.encode(to_encode, SECRET_KEY, algorithm=ALGORITHM)


@router.post("/signup")
def signup(payload: SignupRequest, db: Session = Depends(get_db)):
    email = payload.email
    password = payload.password
    role = (payload.role or "PATIENT").upper()
    patient_id = payload.patient_id
    provider_id = payload.provider_id

    # Check if email already exists
    if db.query(User).filter(User.email == email).first():
        raise HTTPException(status_code=400, detail="Email already registered")

    # Validate linkage based on role
    if role == "PATIENT":
        if not patient_id:
            raise HTTPException(status_code=400, detail="Patient ID required for patient signup")
        row = db.execute(text("SELECT id, active FROM patients WHERE id = :id"), {"id": patient_id}).fetchone()
        if not row:
            raise HTTPException(status_code=404, detail="Patient not found")
        if not row["active"]:
            raise HTTPException(status_code=400, detail="Patient is not active")
        user = User(email=email, hashed_password=hash_password(password), role=role, patient_id=row["id"])

    elif role == "PROVIDER":
        if not provider_id:
            raise HTTPException(status_code=400, detail="Provider ID required for provider signup")
        row = db.execute(text("SELECT id, active FROM providers WHERE id = :id"), {"id": provider_id}).fetchone()
        if not row:
            raise HTTPException(status_code=404, detail="Provider not found")
        if not row["active"]:
            raise HTTPException(status_code=400, detail="Provider is not active")
        user = User(email=email, hashed_password=hash_password(password), role=role, provider_id=row["id"])

    elif role == "ADMIN":
        # Admin accounts don’t need linkage
        user = User(email=email, hashed_password=hash_password(password), role=role)

    else:
        raise HTTPException(status_code=400, detail="Invalid role")

    db.add(user)
    db.commit()
    db.refresh(user)
    return {"id": user.id, "email": user.email, "role": user.role}


@router.post("/login")
def login(form_data: OAuth2PasswordRequestForm = Depends(), db: Session = Depends(get_db)):
    user = db.query(User).filter(User.email == form_data.username).first()
    if not user or not verify_password(form_data.password, user.hashed_password):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid credentials")
    # include linked ids in token if present
    payload = {"sub": str(user.id), "role": user.role}
    if getattr(user, "patient_id", None):
        payload["patient_id"] = user.patient_id
    if getattr(user, "provider_id", None):
        payload["provider_id"] = user.provider_id
    token = create_access_token(payload)
    return {"access_token": token, "token_type": "bearer"}

