#!/usr/bin/env bash
set -euo pipefail

cd /opt/clinicslot

if ! command -v node >/dev/null 2>&1; then
  dnf module enable -y nodejs:20 || true
  dnf install -y nodejs npm
fi

source .venv/bin/activate
pip install python-multipart >/dev/null

cat > api/app/main.py <<'PY'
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
PY

systemctl restart clinicslot-api

if [ ! -d frontend ]; then
  npm create vite@latest frontend -- --template react
fi

cd frontend
npm install
npm install lucide-react

cat > .env <<'EOF'
VITE_API_BASE_URL=http://192.168.77.10:8000
EOF

cat > index.html <<'EOF'
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>ClinicSlot</title>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.jsx"></script>
  </body>
</html>
EOF

cat > src/main.jsx <<'EOF'
import React, { useEffect, useMemo, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { Activity, CalendarCheck, CheckCircle2, Clock, RefreshCw, Search, XCircle } from 'lucide-react';
import './styles.css';

const API = import.meta.env.VITE_API_BASE_URL || 'http://192.168.77.10:8000';

async function request(path, options = {}) {
  const res = await fetch(`${API}${path}`, {
    headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
    ...options,
  });
  const text = await res.text();
  const data = text ? JSON.parse(text) : null;
  if (!res.ok) throw new Error(data?.detail || `HTTP ${res.status}`);
  return data;
}

function App() {
  const [tab, setTab] = useState('book');
  const [ready, setReady] = useState(null);
  const [clinics, setClinics] = useState([]);
  const [services, setServices] = useState([]);
  const [providers, setProviders] = useState([]);
  const [appointments, setAppointments] = useState([]);
  const [slots, setSlots] = useState([]);
  const [message, setMessage] = useState('');
  const [loading, setLoading] = useState(false);
  const [form, setForm] = useState({
    clinic_id: 1,
    service_id: 1,
    provider_id: 1,
    patient_id: 7,
    date: '2026-06-08',
    status: '',
  });

  const providerMap = useMemo(() => Object.fromEntries(providers.map((p) => [p.id, p])), [providers]);
  const serviceMap = useMemo(() => Object.fromEntries(services.map((s) => [s.id, s])), [services]);

  async function loadBase() {
    setLoading(true);
    setMessage('');
    try {
      const [r, c, s, p, a] = await Promise.all([
        request('/ready'),
        request('/catalog/clinics'),
        request('/catalog/services'),
        request('/catalog/providers'),
        request('/appointments'),
      ]);
      setReady(r);
      setClinics(c);
      setServices(s);
      setProviders(p);
      setAppointments(a);
    } catch (err) {
      setMessage(err.message);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadBase();
  }, []);

  async function searchSlots() {
    setLoading(true);
    setMessage('');
    try {
      const data = await request(`/availability?clinic_id=${form.clinic_id}&service_id=${form.service_id}&date=${form.date}`);
      setSlots(data.slots);
      setMessage(`Found ${data.slots.length} available slots.`);
    } catch (err) {
      setMessage(err.message);
    } finally {
      setLoading(false);
    }
  }

  async function holdAndConfirm(slot) {
    setLoading(true);
    setMessage('');
    try {
      const hold = await request('/slot-holds', {
        method: 'POST',
        body: JSON.stringify({
          patient_id: Number(form.patient_id),
          provider_id: slot.provider_id,
          clinic_id: Number(form.clinic_id),
          service_id: slot.service_id,
          starts_at: slot.starts_at,
        }),
      });
      const confirmed = await request('/appointments/confirm', {
        method: 'POST',
        body: JSON.stringify({ hold_id: hold.hold_id, booking_source: 'MANUAL' }),
      });
      setMessage(`Appointment confirmed: #${confirmed.appointment_id}`);
      await loadBase();
      await searchSlots();
    } catch (err) {
      setMessage(err.message);
    } finally {
      setLoading(false);
    }
  }

  async function transition(id, action) {
    setLoading(true);
    setMessage('');
    try {
      await request(`/appointments/${id}/${action}`, { method: 'PATCH' });
      setMessage(`Appointment ${id} updated.`);
      await loadBase();
    } catch (err) {
      setMessage(err.message);
    } finally {
      setLoading(false);
    }
  }

  const filteredAppointments = appointments.filter((a) => {
    if (form.status && a.status !== form.status) return false;
    if (form.provider_id && Number(form.provider_id) !== a.provider_id && tab === 'schedule') return false;
    return true;
  });

  return (
    <main>
      <header className="topbar">
        <div>
          <h1>ClinicSlot</h1>
          <p>Clinic appointment booking lab</p>
        </div>
        <button onClick={loadBase} disabled={loading}><RefreshCw size={16} />Refresh</button>
      </header>

      <section className="status">
        <div><Activity size={18} /><span>API</span><b>{ready?.status || '...'}</b></div>
        <div><CheckCircle2 size={18} /><span>PostgreSQL</span><b>{ready?.checks?.postgresql || '...'}</b></div>
        <div><CheckCircle2 size={18} /><span>Redis</span><b>{ready?.checks?.redis || '...'}</b></div>
        <div><CalendarCheck size={18} /><span>Appointments</span><b>{appointments.length}</b></div>
      </section>

      <nav className="tabs">
        <button className={tab === 'book' ? 'active' : ''} onClick={() => setTab('book')}>Book</button>
        <button className={tab === 'appointments' ? 'active' : ''} onClick={() => setTab('appointments')}>Appointments</button>
        <button className={tab === 'schedule' ? 'active' : ''} onClick={() => setTab('schedule')}>Provider Schedule</button>
      </nav>

      {message && <div className="message">{message}</div>}

      {tab === 'book' && (
        <section className="panel">
          <h2>Book Appointment</h2>
          <div className="controls">
            <label>Clinic<select value={form.clinic_id} onChange={(e) => setForm({ ...form, clinic_id: e.target.value })}>{clinics.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></label>
            <label>Service<select value={form.service_id} onChange={(e) => setForm({ ...form, service_id: e.target.value })}>{services.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
            <label>Patient ID<input value={form.patient_id} onChange={(e) => setForm({ ...form, patient_id: e.target.value })} /></label>
            <label>Date<input type="date" value={form.date} onChange={(e) => setForm({ ...form, date: e.target.value })} /></label>
            <button onClick={searchSlots} disabled={loading}><Search size={16} />Search</button>
          </div>
          <div className="grid">
            {slots.map((slot) => (
              <article className="slot" key={`${slot.provider_id}-${slot.starts_at}`}>
                <b>{slot.provider_name}</b>
                <span>{new Date(slot.starts_at).toLocaleString()} - {new Date(slot.ends_at).toLocaleTimeString()}</span>
                <small>{slot.service_name}</small>
                <button onClick={() => holdAndConfirm(slot)} disabled={loading}><Clock size={15} />Hold & Confirm</button>
              </article>
            ))}
          </div>
        </section>
      )}

      {(tab === 'appointments' || tab === 'schedule') && (
        <section className="panel">
          <h2>{tab === 'schedule' ? 'Provider Schedule' : 'Appointments'}</h2>
          <div className="controls">
            {tab === 'schedule' && <label>Provider<select value={form.provider_id} onChange={(e) => setForm({ ...form, provider_id: e.target.value })}>{providers.map((p) => <option key={p.id} value={p.id}>{p.display_name}</option>)}</select></label>}
            <label>Status<select value={form.status} onChange={(e) => setForm({ ...form, status: e.target.value })}><option value="">All</option><option>CONFIRMED</option><option>CANCELLED</option><option>COMPLETED</option><option>NO_SHOW</option></select></label>
          </div>
          <div className="table">
            {filteredAppointments.map((a) => (
              <div className="row" key={a.id}>
                <b>#{a.id}</b>
                <span>{providerMap[a.provider_id]?.display_name || `Provider ${a.provider_id}`}</span>
                <span>{serviceMap[a.service_id]?.name || `Service ${a.service_id}`}</span>
                <span>{new Date(a.starts_at).toLocaleString()}</span>
                <span className={`badge ${a.status.toLowerCase()}`}>{a.status}</span>
                {a.status === 'CONFIRMED' && (
                  <span className="actions">
                    <button onClick={() => transition(a.id, 'cancel')}><XCircle size={14} />Cancel</button>
                    <button onClick={() => transition(a.id, 'complete')}><CheckCircle2 size={14} />Complete</button>
                    <button onClick={() => transition(a.id, 'no-show')}>No-show</button>
                  </span>
                )}
              </div>
            ))}
          </div>
        </section>
      )}
    </main>
  );
}

createRoot(document.getElementById('root')).render(<App />);
EOF

cat > src/styles.css <<'EOF'
:root {
  font-family: Inter, ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
  color: #1c2430;
  background: #eef2f5;
}
* { box-sizing: border-box; }
body { margin: 0; }
main { min-height: 100vh; }
.topbar {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: 22px 28px;
  background: #ffffff;
  border-bottom: 1px solid #d6dde5;
}
h1 { margin: 0; font-size: 25px; letter-spacing: 0; }
h2 { margin: 0 0 16px; font-size: 19px; letter-spacing: 0; }
p { margin: 4px 0 0; color: #657181; }
button {
  border: 1px solid #b8c3cf;
  background: #ffffff;
  color: #1f334a;
  min-height: 36px;
  border-radius: 6px;
  padding: 8px 12px;
  display: inline-flex;
  align-items: center;
  gap: 7px;
  cursor: pointer;
}
button:hover { background: #f4f7fa; }
button:disabled { opacity: .55; cursor: default; }
.status {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 12px;
  padding: 16px 28px;
}
.status div, .panel {
  background: #ffffff;
  border: 1px solid #d6dde5;
  border-radius: 8px;
}
.status div {
  min-height: 72px;
  display: grid;
  grid-template-columns: 24px 1fr;
  grid-template-rows: auto auto;
  gap: 2px 8px;
  align-items: center;
  padding: 14px;
}
.status b { grid-column: 2; font-size: 18px; }
.tabs {
  display: flex;
  gap: 8px;
  padding: 0 28px 16px;
}
.tabs button.active { background: #244d72; color: white; border-color: #244d72; }
.panel { margin: 0 28px 28px; padding: 18px; }
.message {
  margin: 0 28px 14px;
  padding: 10px 12px;
  border: 1px solid #c9d6e2;
  background: #f9fbfd;
  border-radius: 6px;
}
.controls {
  display: grid;
  grid-template-columns: repeat(5, minmax(130px, 1fr));
  gap: 12px;
  align-items: end;
  margin-bottom: 16px;
}
label { display: grid; gap: 5px; font-size: 13px; color: #536171; }
select, input {
  width: 100%;
  min-height: 36px;
  border: 1px solid #bdc8d4;
  border-radius: 6px;
  padding: 7px 9px;
  background: white;
  font: inherit;
}
.grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(235px, 1fr));
  gap: 10px;
}
.slot {
  border: 1px solid #d8e0e8;
  border-radius: 8px;
  padding: 12px;
  display: grid;
  gap: 7px;
  background: #fbfcfd;
}
.slot small { color: #657181; }
.table { display: grid; gap: 8px; }
.row {
  display: grid;
  grid-template-columns: 60px 1.4fr 1.2fr 1.5fr 110px minmax(230px, auto);
  gap: 10px;
  align-items: center;
  padding: 10px;
  border: 1px solid #d8e0e8;
  border-radius: 8px;
  background: #fbfcfd;
}
.badge {
  display: inline-flex;
  justify-content: center;
  border-radius: 999px;
  padding: 5px 8px;
  font-size: 12px;
  background: #e8eef5;
}
.badge.confirmed { background: #e7f4ed; color: #11643c; }
.badge.cancelled { background: #f8e8e8; color: #8a1f1f; }
.badge.completed { background: #e7eef9; color: #254d7a; }
.badge.no_show { background: #fff2d9; color: #705000; }
.actions { display: flex; gap: 6px; flex-wrap: wrap; }
.actions button { min-height: 31px; padding: 6px 8px; font-size: 12px; }
@media (max-width: 900px) {
  .status, .controls { grid-template-columns: 1fr 1fr; }
  .row { grid-template-columns: 1fr; }
}
EOF

firewall-cmd --permanent --add-port=5173/tcp >/dev/null || true
firewall-cmd --reload >/dev/null || true

cat > /etc/systemd/system/clinicslot-frontend.service <<'EOF'
[Unit]
Description=ClinicSlot Vite Frontend
After=network-online.target
Wants=network-online.target

[Service]
User=root
Group=root
WorkingDirectory=/opt/clinicslot/frontend
ExecStart=/usr/bin/npm run dev -- --host 0.0.0.0
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now clinicslot-frontend
systemctl status clinicslot-frontend --no-pager

echo
echo "Frontend v1 applied. Open: http://192.168.77.10:5173"

