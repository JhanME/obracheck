"""Panel web de demo: un compañero dispara alertas simuladas sobre una obra seguida.

- GET  /demo                      página HTML (pública; las acciones exigen la ADMIN_KEY).
- GET  /api/v1/admin/demo/status  estado de la obra, últimas alertas y entregas (admin).
- POST /api/v1/admin/demo/trigger escenario: paralizar | reanudar | avance (admin).
Cada escenario está pensado para generar SIEMPRE una alerta nueva (simulated=true).
"""

from pathlib import Path

from fastapi import APIRouter, Depends
from fastapi.responses import HTMLResponse
from pydantic import BaseModel
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException, require_admin_key
from app.enums import ALERT_LABELS, WorkStatus
from app.models import Event, Notification, Snapshot, Subscription, Work
from app.routers.admin import apply_simulated_changes
from app.services.email_delivery import deliver_pending_emails
from app.utils import to_utc_iso

page_router = APIRouter(include_in_schema=False)
router = APIRouter(prefix="/admin/demo", tags=["Administración y Demo"], dependencies=[Depends(require_admin_key)])

PANEL_HTML = (Path(__file__).resolve().parent.parent / "static" / "demo_panel.html")


@page_router.get("/demo", response_class=HTMLResponse)
def demo_page():
    return HTMLResponse(PANEL_HTML.read_text(encoding="utf-8"), headers={"Cache-Control": "no-store"})


class TriggerRequest(BaseModel):
    cui: str | None = None
    work_id: str | None = None
    scenario: str  # paralizar | reanudar | avance


def _find_work(db: Session, cui: str | None, work_id: str | None) -> Work:
    q = db.query(Work)
    work = q.filter(Work.id == work_id).first() if work_id else (q.filter(Work.cui == (cui or "").strip()).first() if cui else None)
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada (revisa el CUI).")
    return work


def _status(db: Session, work: Work) -> dict:
    snap = db.get(Snapshot, work.current_snapshot_id) if work.current_snapshot_id else None
    followers = [s.user_id for s in db.query(Subscription).filter(Subscription.enabled.is_(True)).all()
                 if work.id in (s.work_ids or []) and s.follow_enabled]
    events = db.query(Event).filter(Event.work_id == work.id).order_by(Event.detected_at.desc()).limit(5).all()
    ev_ids = [e.id for e in events]
    notifs = db.query(Notification).filter(Notification.event_id.in_(ev_ids)).all() if ev_ids else []
    by_event: dict[str, list] = {}
    for n in notifs:
        by_event.setdefault(n.event_id, []).append({"channel": n.channel, "status": n.status, "user_id": n.user_id,
                                                    "last_error": n.last_error})
    return {
        "work": {"id": work.id, "cui": work.cui, "name": work.name, "district": work.district,
                 "status": work.current_status, "physical_actual": snap.physical_actual if snap else None},
        "followers": followers,
        "can": {"paralizar": work.current_status != WorkStatus.PARALIZADA.value,
                "reanudar": work.current_status == WorkStatus.PARALIZADA.value, "avance": True},
        "events": [{"id": e.id, "type": e.type, "label": ALERT_LABELS.get(e.type, e.type), "simulated": e.simulated,
                    "detected_at": to_utc_iso(e.detected_at), "deliveries": by_event.get(e.id, [])} for e in events],
    }


@router.get("/status")
def demo_status(cui: str | None = None, work_id: str | None = None, db: Session = Depends(get_db)):
    return _status(db, _find_work(db, cui, work_id))


@router.post("/trigger")
def demo_trigger(body: TriggerRequest, db: Session = Depends(get_db)):
    work = _find_work(db, body.cui, body.work_id)
    snap = db.get(Snapshot, work.current_snapshot_id) if work.current_snapshot_id else None
    if body.scenario == "paralizar":
        if work.current_status == WorkStatus.PARALIZADA.value:
            raise ApiException(409, "conflict", "La obra ya está paralizada: usa «Reanudar».")
        changes = {"status": WorkStatus.PARALIZADA.value}
    elif body.scenario == "reanudar":
        if work.current_status != WorkStatus.PARALIZADA.value:
            raise ApiException(409, "conflict", "La obra no está paralizada: usa «Paralizar».")
        changes = {"status": WorkStatus.EN_EJECUCION.value}
    elif body.scenario == "avance":
        current = (snap.physical_actual if snap and snap.physical_actual is not None else 0.0)
        changes = {"physical_actual": round(min(100.0, current + 5.0) if current < 100 else 5.0, 1)}
    else:
        raise ApiException(422, "validation_error", "Escenario no válido.", {"scenario": ["paralizar", "reanudar", "avance"]})
    _, evs = apply_simulated_changes(db, work, changes)
    deliver_pending_emails(db)  # el correo sale al instante, sin esperar al scheduler
    return {"events_created": [{"id": e.id, "type": e.type, "label": ALERT_LABELS.get(e.type, e.type)} for e in evs],
            **_status(db, work)}
