# ClinicSlot Runbook

## VM Addresses

| VM | IP | Purpose |
|---|---:|---|
| app-vm | 192.168.77.10 | FastAPI app and worker |
| data-vm | 192.168.77.11 | PostgreSQL and Redis |
| monitoring-vm | 192.168.77.12 | Prometheus and Grafana |

## API Service

Start:

```bash
systemctl start clinicslot-api
