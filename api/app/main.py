from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Gauge, generate_latest
from redis import Redis
from sqlalchemy import create_engine, text
from starlette.responses import Response

from api.app.core.config import settings
from api.app.modules.appointments.routes import router as appointments_router
from api.app.modules.availability.routes import router as availability_router
from api.app.modules.booking.routes import router as booking_router
from api.app.modules.catalog.routes import router as catalog_router
from api.app.modules.auth.routes import router as auth_router
from api.app.modules.admin.routes import router as admin_router

app = FastAPI(title=settings.app_name)

app.add_middleware(
    CORSMiddleware,
    allow_origins=[
        "http://192.168.77.10:5173",
        "http://localhost:5173",
        "http://127.0.0.1:5173",
    ],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(catalog_router)
app.include_router(availability_router)
app.include_router(appointments_router)
app.include_router(booking_router)
app.include_router(auth_router)
app.include_router(admin_router)

REQUESTS_TOTAL = Counter("clinicslot_http_requests_total", "Total HTTP requests received by ClinicSlot", ["endpoint"])
DEPENDENCY_UP = Gauge("clinicslot_dependency_up", "Dependency health status. 1 means up, 0 means down.", ["dependency"])


@app.get("/health")
def health():
    REQUESTS_TOTAL.labels(endpoint="/health").inc()
    return {"status": "ok", "app": settings.app_name}


@app.get("/ready")
def ready():
    REQUESTS_TOTAL.labels(endpoint="/ready").inc()
    checks = {"postgresql": "unknown", "redis": "unknown"}
    try:
        engine = create_engine(settings.database_url, pool_pre_ping=True)
        with engine.connect() as conn:
            conn.execute(text("select 1"))
        checks["postgresql"] = "ok"
        DEPENDENCY_UP.labels(dependency="postgresql").set(1)
    except Exception as exc:
        checks["postgresql"] = "error: {}".format(type(exc).__name__)
        DEPENDENCY_UP.labels(dependency="postgresql").set(0)
    try:
        redis = Redis.from_url(settings.redis_url, socket_connect_timeout=2)
        redis.ping()
        checks["redis"] = "ok"
        DEPENDENCY_UP.labels(dependency="redis").set(1)
    except Exception as exc:
        checks["redis"] = "error: {}".format(type(exc).__name__)
        DEPENDENCY_UP.labels(dependency="redis").set(0)
    overall = "ok" if all(value == "ok" for value in checks.values()) else "degraded"
    return {"status": overall, "checks": checks}


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)
