#!/usr/bin/env bash
set -euo pipefail

cd /opt/clinicslot/frontend

cat > .env <<'EOF'
VITE_API_BASE_URL=/api
EOF

cat > src/main.jsx <<'EOF'
import React, { useEffect, useMemo, useState } from 'react';
import { createRoot } from 'react-dom/client';
import {
  Activity,
  AlertCircle,
  Calendar,
  CalendarCheck,
  Check,
  CheckCircle2,
  CircleDot,
  Clock,
  Database,
  RefreshCw,
  Search,
  Server,
  Stethoscope,
  UserRound,
  X,
} from 'lucide-react';
import './styles.css';

const API = import.meta.env.VITE_API_BASE_URL || '/api';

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

function fmtDateTime(value) {
  return new Date(value).toLocaleString([], {
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  });
}

function fmtTime(value) {
  return new Date(value).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
}

function StatusPill({ value }) {
  return <span className={`status-pill ${String(value).toLowerCase()}`}>{value}</span>;
}

function App() {
  const [view, setView] = useState('booking');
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
  const confirmed = appointments.filter((a) => a.status === 'CONFIRMED').length;
  const completed = appointments.filter((a) => a.status === 'COMPLETED').length;
  const cancelled = appointments.filter((a) => a.status === 'CANCELLED').length;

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
      setForm((current) => ({
        ...current,
        clinic_id: current.clinic_id || c[0]?.id || 1,
        service_id: current.service_id || s[0]?.id || 1,
        provider_id: current.provider_id || p[0]?.id || 1,
      }));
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
      setMessage(`Found ${data.slots.length} bookable slots for ${form.date}.`);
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
      const confirmedAppt = await request('/appointments/confirm', {
        method: 'POST',
        body: JSON.stringify({ hold_id: hold.hold_id, booking_source: 'MANUAL' }),
      });
      setMessage(`Appointment #${confirmedAppt.appointment_id} confirmed.`);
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
      setMessage(`Appointment #${id} updated.`);
      await loadBase();
    } catch (err) {
      setMessage(err.message);
    } finally {
      setLoading(false);
    }
  }

  const filteredAppointments = appointments.filter((a) => {
    if (form.status && a.status !== form.status) return false;
    if (view === 'schedule' && Number(form.provider_id) !== a.provider_id) return false;
    return true;
  });

  return (
    <div className="shell">
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-mark"><Stethoscope size={22} /></div>
          <div>
            <b>ClinicSlot</b>
            <span>Care operations</span>
          </div>
        </div>
        <nav>
          <button className={view === 'booking' ? 'active' : ''} onClick={() => setView('booking')}><Calendar size={18} />Booking</button>
          <button className={view === 'appointments' ? 'active' : ''} onClick={() => setView('appointments')}><CalendarCheck size={18} />Appointments</button>
          <button className={view === 'schedule' ? 'active' : ''} onClick={() => setView('schedule')}><UserRound size={18} />Provider Schedule</button>
          <button className={view === 'ops' ? 'active' : ''} onClick={() => setView('ops')}><Activity size={18} />Ops Status</button>
        </nav>
      </aside>

      <main className="workspace">
        <header className="topbar">
          <div>
            <h1>{view === 'booking' ? 'Book Appointment' : view === 'appointments' ? 'Appointment Console' : view === 'schedule' ? 'Provider Schedule' : 'Operations Status'}</h1>
            <p>VM-hosted clinic booking platform backed by PostgreSQL, Redis, Prometheus, and Grafana.</p>
          </div>
          <button className="primary-lite" onClick={loadBase} disabled={loading}><RefreshCw size={16} />Refresh</button>
        </header>

        <section className="metrics">
          <div className="metric"><Server size={19} /><span>API</span><b>{ready?.status || '...'}</b></div>
          <div className="metric"><Database size={19} /><span>PostgreSQL</span><b>{ready?.checks?.postgresql || '...'}</b></div>
          <div className="metric"><CircleDot size={19} /><span>Redis</span><b>{ready?.checks?.redis || '...'}</b></div>
          <div className="metric"><CalendarCheck size={19} /><span>Confirmed</span><b>{confirmed}</b></div>
        </section>

        {message && <div className="notice"><AlertCircle size={17} />{message}</div>}

        {view === 'booking' && (
          <section className="content-card">
            <div className="section-head">
              <div><h2>Availability Search</h2><p>Select service and date, then reserve a visible slot.</p></div>
              <button className="primary" onClick={searchSlots} disabled={loading}><Search size={16} />Search Slots</button>
            </div>
            <div className="form-grid">
              <label>Clinic<select value={form.clinic_id} onChange={(e) => setForm({ ...form, clinic_id: e.target.value })}>{clinics.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></label>
              <label>Service<select value={form.service_id} onChange={(e) => setForm({ ...form, service_id: e.target.value })}>{services.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
              <label>Patient ID<input value={form.patient_id} onChange={(e) => setForm({ ...form, patient_id: e.target.value })} /></label>
              <label>Date<input type="date" value={form.date} onChange={(e) => setForm({ ...form, date: e.target.value })} /></label>
            </div>
            <div className="slot-grid">
              {slots.map((slot) => (
                <article className="slot-card" key={`${slot.provider_id}-${slot.starts_at}`}>
                  <div className="slot-top"><b>{slot.provider_name}</b><span>{fmtTime(slot.starts_at)}</span></div>
                  <p>{fmtDateTime(slot.starts_at)} to {fmtTime(slot.ends_at)}</p>
                  <small>{slot.service_name}</small>
                  <button onClick={() => holdAndConfirm(slot)} disabled={loading}><Clock size={15} />Hold & Confirm</button>
                </article>
              ))}
              {!slots.length && <div className="empty">Search for availability to show bookable slots.</div>}
            </div>
          </section>
        )}

        {(view === 'appointments' || view === 'schedule') && (
          <section className="content-card">
            <div className="section-head">
              <div><h2>{view === 'schedule' ? 'Provider Day View' : 'Appointment Management'}</h2><p>Review appointment status and update provider outcomes.</p></div>
            </div>
            <div className="form-grid compact">
              {view === 'schedule' && <label>Provider<select value={form.provider_id} onChange={(e) => setForm({ ...form, provider_id: e.target.value })}>{providers.map((p) => <option key={p.id} value={p.id}>{p.display_name}</option>)}</select></label>}
              <label>Status<select value={form.status} onChange={(e) => setForm({ ...form, status: e.target.value })}><option value="">All</option><option>CONFIRMED</option><option>CANCELLED</option><option>COMPLETED</option><option>NO_SHOW</option></select></label>
            </div>
            <div className="appt-table">
              <div className="table-head"><span>ID</span><span>Provider</span><span>Service</span><span>Start</span><span>Status</span><span>Actions</span></div>
              {filteredAppointments.map((a) => (
                <div className="table-row" key={a.id}>
                  <b>#{a.id}</b>
                  <span>{providerMap[a.provider_id]?.display_name || `Provider ${a.provider_id}`}</span>
                  <span>{serviceMap[a.service_id]?.name || `Service ${a.service_id}`}</span>
                  <span>{fmtDateTime(a.starts_at)}</span>
                  <StatusPill value={a.status} />
                  <span className="row-actions">
                    {a.status === 'CONFIRMED' ? (
                      <>
                        <button onClick={() => transition(a.id, 'cancel')}><X size={14} />Cancel</button>
                        <button onClick={() => transition(a.id, 'complete')}><Check size={14} />Complete</button>
                        <button onClick={() => transition(a.id, 'no-show')}>No-show</button>
                      </>
                    ) : <span className="muted">Closed</span>}
                  </span>
                </div>
              ))}
            </div>
          </section>
        )}

        {view === 'ops' && (
          <section className="ops-grid">
            <div className="content-card">
              <h2>Service Health</h2>
              <div className="ops-list">
                <div><Server size={18} />API readiness <b>{ready?.status || '...'}</b></div>
                <div><Database size={18} />PostgreSQL <b>{ready?.checks?.postgresql || '...'}</b></div>
                <div><CircleDot size={18} />Redis <b>{ready?.checks?.redis || '...'}</b></div>
              </div>
            </div>
            <div className="content-card">
              <h2>Appointment Mix</h2>
              <div className="mix">
                <div><b>{confirmed}</b><span>Confirmed</span></div>
                <div><b>{completed}</b><span>Completed</span></div>
                <div><b>{cancelled}</b><span>Cancelled</span></div>
                <div><b>{appointments.length}</b><span>Total</span></div>
              </div>
            </div>
          </section>
        )}
      </main>
    </div>
  );
}

createRoot(document.getElementById('root')).render(<App />);
EOF

cat > src/styles.css <<'EOF'
:root {
  font-family: Inter, ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
  color: #182230;
  background: #edf1f5;
}
* { box-sizing: border-box; }
body { margin: 0; }
button, input, select { font: inherit; }
.shell { min-height: 100vh; display: grid; grid-template-columns: 250px 1fr; }
.sidebar {
  background: #16283a;
  color: #edf6ff;
  padding: 22px 16px;
  display: flex;
  flex-direction: column;
  gap: 26px;
}
.brand { display: flex; gap: 12px; align-items: center; padding: 4px 6px; }
.brand-mark { width: 42px; height: 42px; display: grid; place-items: center; background: #e8f2ed; color: #174f3d; border-radius: 8px; }
.brand b { display: block; font-size: 19px; letter-spacing: 0; }
.brand span { color: #a8bacb; font-size: 13px; }
nav { display: grid; gap: 6px; }
nav button {
  width: 100%;
  justify-content: flex-start;
  border: 0;
  background: transparent;
  color: #c7d5e3;
  min-height: 40px;
  padding: 9px 10px;
}
nav button.active, nav button:hover { background: #25445f; color: white; }
.workspace { min-width: 0; }
.topbar {
  min-height: 96px;
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: 22px 28px;
  background: #ffffff;
  border-bottom: 1px solid #d6dee8;
}
h1, h2 { margin: 0; letter-spacing: 0; }
h1 { font-size: 24px; }
h2 { font-size: 18px; }
p { margin: 5px 0 0; color: #687587; }
button {
  min-height: 36px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 7px;
  border: 1px solid #b8c6d4;
  background: #ffffff;
  color: #1b344d;
  border-radius: 7px;
  padding: 8px 12px;
  cursor: pointer;
}
button:hover { background: #f4f8fb; }
button:disabled { opacity: .58; cursor: default; }
.primary { background: #1f5f7a; border-color: #1f5f7a; color: white; }
.primary:hover { background: #194f66; }
.primary-lite { background: #f6fafc; }
.metrics { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; padding: 18px 28px; }
.metric, .content-card, .notice {
  background: #ffffff;
  border: 1px solid #d5dee7;
  border-radius: 8px;
}
.metric {
  min-height: 78px;
  padding: 15px;
  display: grid;
  grid-template-columns: 26px 1fr;
  grid-template-rows: auto auto;
  gap: 3px 8px;
  align-items: center;
}
.metric b { grid-column: 2; font-size: 18px; }
.notice { margin: 0 28px 14px; padding: 10px 12px; display: flex; align-items: center; gap: 8px; }
.content-card { margin: 0 28px 28px; padding: 18px; }
.section-head { display: flex; justify-content: space-between; gap: 16px; align-items: start; margin-bottom: 18px; }
.form-grid { display: grid; grid-template-columns: repeat(4, minmax(160px, 1fr)); gap: 12px; margin-bottom: 18px; }
.form-grid.compact { grid-template-columns: repeat(2, minmax(180px, 260px)); }
label { display: grid; gap: 6px; color: #526174; font-size: 13px; }
select, input {
  min-height: 38px;
  border: 1px solid #b9c7d5;
  border-radius: 7px;
  padding: 8px 10px;
  background: white;
  color: #182230;
}
.slot-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(245px, 1fr)); gap: 10px; }
.slot-card {
  background: #fbfcfd;
  border: 1px solid #d8e1ea;
  border-radius: 8px;
  padding: 13px;
  display: grid;
  gap: 8px;
}
.slot-top { display: flex; justify-content: space-between; gap: 8px; }
.slot-top span { color: #1f5f7a; font-weight: 700; }
.slot-card p { color: #26384c; }
.slot-card small { color: #6b7889; }
.empty { grid-column: 1 / -1; padding: 24px; text-align: center; color: #6b7889; border: 1px dashed #bac8d6; border-radius: 8px; }
.appt-table { display: grid; gap: 8px; }
.table-head, .table-row {
  display: grid;
  grid-template-columns: 70px 1.35fr 1.15fr 1.1fr 115px minmax(260px, auto);
  gap: 10px;
  align-items: center;
}
.table-head { padding: 0 10px 4px; color: #687587; font-size: 12px; text-transform: uppercase; }
.table-row { padding: 10px; background: #fbfcfd; border: 1px solid #d8e1ea; border-radius: 8px; }
.status-pill { border-radius: 999px; padding: 5px 9px; text-align: center; font-size: 12px; font-weight: 700; background: #e8eef5; }
.status-pill.confirmed { background: #e6f4ee; color: #0f6843; }
.status-pill.cancelled { background: #f9e6e6; color: #962424; }
.status-pill.completed { background: #e6eef9; color: #26527e; }
.status-pill.no_show { background: #fff1d6; color: #755100; }
.row-actions { display: flex; flex-wrap: wrap; gap: 6px; }
.row-actions button { min-height: 31px; padding: 6px 8px; font-size: 12px; }
.muted { color: #7a8796; }
.ops-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 16px; margin-right: 28px; }
.ops-grid .content-card { margin-right: 0; }
.ops-list { display: grid; gap: 10px; margin-top: 14px; }
.ops-list div { display: flex; justify-content: space-between; align-items: center; gap: 10px; padding: 12px; background: #fbfcfd; border: 1px solid #d8e1ea; border-radius: 8px; }
.mix { display: grid; grid-template-columns: repeat(4, 1fr); gap: 10px; margin-top: 14px; }
.mix div { padding: 14px; background: #fbfcfd; border: 1px solid #d8e1ea; border-radius: 8px; }
.mix b { display: block; font-size: 24px; }
.mix span { color: #687587; }
@media (max-width: 1050px) {
  .shell { grid-template-columns: 1fr; }
  .sidebar { position: static; }
  nav { grid-template-columns: repeat(4, 1fr); }
  .metrics, .form-grid, .ops-grid { grid-template-columns: 1fr 1fr; }
  .table-head { display: none; }
  .table-row { grid-template-columns: 1fr; }
}
@media (max-width: 680px) {
  nav, .metrics, .form-grid, .ops-grid { grid-template-columns: 1fr; }
  .topbar, .section-head { flex-direction: column; align-items: stretch; }
}
EOF

npm run build
rm -rf /usr/share/nginx/html/clinicslot/*
cp -r dist/* /usr/share/nginx/html/clinicslot/
systemctl restart nginx

echo "SaaS frontend v2 built and deployed at http://192.168.77.10"

