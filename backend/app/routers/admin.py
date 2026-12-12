import hashlib
import json
from uuid import uuid4

from fastapi import APIRouter, Depends, File, Form, UploadFile
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException, require_admin_key
from app.models import Ingestion, Notification, Snapshot, Source, Work, utcnow
from app.schemas import SimulateEventRequest
from app.services.event_engine import evaluate_snapshot_transition, run_deadline_check_all
from app.services.ingestion import ingest_csv_bytes
from app.services.scheduler import job_deliver_queue
from app.utils import to_utc_iso

router = APIRouter(prefix="/admin", tags=["Administración y Demo"], dependencies=[Depends(require_admin_key)])


@router.post("/ingestions", status_code=202)
async def upload_ingestion(
    file: UploadFile = File(...),
    source_label: str = Form(default="csv"),
    db: Session = Depends(get_db),
):
    content = await file.read()
    ing = ingest_csv_bytes(db, content, file.filename or "upload.csv", source_label=source_label)
    return {"id": ing.id, "status": ing.status, **(ing.stats or {})}


@router.get("/ingestions/{ingestion_id}")
def get_ingestion(ingestion_id: str, db: Session = Depends(get_db)):
    ing = db.query(Ingestion).filter(Ingestion.id == ingestion_id).first()
    if not ing:
        raise ApiException(404, "not_found", "Ingesta no encontrada.")
    return {"id": ing.id, "status": ing.status, **(ing.stats or {})}


@router.post("/agent/run", status_code=202)
def run_agent_now(db: Session = Depends(get_db)):
    events_created = run_deadline_check_all(db)
    job_deliver_queue()
    return {"run_id": f"run_{uuid4().hex[:8]}", "events_created": events_created}


@router.post("/simulate-event")
def simulate_event(body: SimulateEventRequest, db: Session = Depends(get_db)):
    work = db.query(Work).filter(Work.id == body.work_id).first()
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")

    prev = (
        db.query(Snapshot)
        .filter(Snapshot.work_id == work.id)
        .order_by(Snapshot.observed_at.desc())
        .first()
    )

    if not db.query(Source).filter(Source.id == "simulated").first():
        db.add(Source(id="simulated", institution="Simulación Demo DevFest", fetched_at=utcnow()))
        db.flush()

    changes = body.changes or {}
    new_snap = Snapshot(
        work_id=work.id,
        status=changes.get("status", prev.status if prev else "en_ejecucion"),
        budget_initial=changes.get("budget_initial", prev.budget_initial if prev else None),
        budget_current=changes.get("budget_current", prev.budget_current if prev else None),
        start_date=prev.start_date if prev else None,
        end_date=prev.end_date if prev else None,
        original_end_date=prev.original_end_date if prev else None,
        physical_planned=changes.get("physical_planned", prev.physical_planned if prev else None),
        physical_actual=changes.get("physical_actual", prev.physical_actual if prev else None),
        financial_progress=changes.get("financial_progress", prev.financial_progress if prev else None),
        source_id="simulated",
        field_sources={"simulated": "simulated"},
        observed_at=utcnow(),
        hash=hashlib.sha256(json.dumps(changes, sort_keys=True, default=str).encode()).hexdigest(),
    )
    db.add(new_snap)
    db.flush()
    work.last_updated_at = utcnow()

    evs = evaluate_snapshot_transition(db, work, prev, new_snap, simulated=True)
    db.commit()
    return {
        "work_id": work.id,
        "snapshot_id": new_snap.id,
        "events_created": [{"id": e.id, "type": e.type, "simulated": e.simulated} for e in evs],
    }


@router.get("/deliveries")
def list_deliveries(db: Session = Depends(get_db)):
    notifs = db.query(Notification).order_by(Notification.created_at.desc()).limit(100).all()
    return {
        "items": [
            {
                "id": n.id,
                "event_id": n.event_id,
                "user_id": n.user_id,
                "channel": n.channel,
                "status": n.status,
                "attempts": n.attempts,
                "sent_at": to_utc_iso(n.sent_at),
            }
            for n in notifs
        ]
    }
