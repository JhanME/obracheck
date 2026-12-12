import base64
import json

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException, get_current_user
from app.enums import Channel
from app.models import Event, Notification, Snapshot, Source, Subscription, User, Work, utcnow
from app.schemas import NotificationPatch
from app.utils import to_utc_iso

router = APIRouter(prefix="/notifications", tags=["Alertas"])


def _encode_cursor(offset: int) -> str:
    return base64.b64encode(json.dumps({"offset": offset}).encode()).decode()


def _decode_cursor(cursor: str | None) -> int:
    if not cursor:
        return 0
    try:
        return max(0, int(json.loads(base64.b64decode(cursor.encode()).decode()).get("offset", 0)))
    except Exception:
        return 0


@router.get("")
def list_notifications(
    unread_only: bool = False,
    limit: int = Query(default=50, ge=1, le=200),
    cursor: str | None = None,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    q = (
        db.query(Notification, Event)
        .join(Event, Notification.event_id == Event.id)
        .filter(Notification.user_id == user.id, Notification.channel == Channel.INBOX.value)
    )
    if unread_only:
        q = q.filter(Notification.read_at.is_(None))
    rows = q.order_by(Notification.created_at.desc()).all()

    offset = _decode_cursor(cursor)
    page = rows[offset : offset + limit]
    next_cursor = _encode_cursor(offset + limit) if (offset + limit) < len(rows) else None

    return {
        "items": [
            {
                "id": n.id,
                "category": ev.type,
                "work_id": ev.work_id,
                "created_at": to_utc_iso(n.created_at),
                "read_at": to_utc_iso(n.read_at),
                "simulated": ev.simulated,
            }
            for n, ev in page
        ],
        "next_cursor": next_cursor,
    }


@router.get("/unread-count")
def unread_count(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    count = (
        db.query(Notification)
        .filter(
            Notification.user_id == user.id,
            Notification.channel == Channel.INBOX.value,
            Notification.read_at.is_(None),
        )
        .count()
    )
    return {"count": count}


@router.post("/read-all", status_code=204)
def read_all(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    db.query(Notification).filter(
        Notification.user_id == user.id,
        Notification.channel == Channel.INBOX.value,
        Notification.read_at.is_(None),
    ).update({"read_at": utcnow()})
    db.commit()


@router.get("/{notification_id}")
def get_notification_detail(
    notification_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    notif = db.query(Notification).filter(Notification.id == notification_id).first()
    if not notif:
        raise ApiException(404, "not_found", "Notificación no encontrada.")
    if notif.user_id != user.id:
        raise ApiException(403, "forbidden", "No tienes permiso para ver esta notificación.")

    ev = db.query(Event).filter(Event.id == notif.event_id).first()
    work = db.query(Work).filter(Work.id == ev.work_id).first()
    snap = (
        db.query(Snapshot)
        .filter(Snapshot.work_id == work.id)
        .order_by(Snapshot.observed_at.desc())
        .first()
    )

    sources = []
    if snap and snap.source_id:
        src = db.query(Source).filter(Source.id == snap.source_id).first()
        if src:
            sources.append(
                {
                    "id": src.id,
                    "institution": src.institution,
                    "url": src.url,
                    "published_at": to_utc_iso(src.published_at),
                    "fetched_at": to_utc_iso(src.fetched_at),
                }
            )

    history = (
        db.query(Event)
        .filter(Event.work_id == work.id, Event.id != ev.id)
        .order_by(Event.detected_at.desc())
        .limit(10)
        .all()
    )

    actions = ["open_work", "follow", "verify"]
    if ev.type in ("A02", "A03", "A05", "A06", "A07"):
        actions.append("prepare_report")

    payload = ev.payload or {}
    return {
        "id": notif.id,
        "category": ev.type,
        "created_at": to_utc_iso(notif.created_at),
        "read_at": to_utc_iso(notif.read_at),
        "simulated": ev.simulated,
        "work": {
            "id": work.id,
            "name": work.name,
            "district": work.district,
            "status": snap.status if snap else "desconocido",
        },
        "event": {
            "id": ev.id,
            "type": ev.type,
            "detected_at": to_utc_iso(ev.detected_at),
            "event_date": payload.get("event_date"),
            "what_changed": payload.get("what_changed", ""),
            "changes": payload.get("changes", []),
            "documented_causes": payload.get("documented_causes", []),
            "possible_impacts": payload.get("possible_impacts", []),
            "suggested_actions": payload.get("suggested_actions", []),
            "orientation": payload.get("orientation", {}),
            "disclaimer": payload.get("disclaimer"),
            "analysis_id": ev.analysis_id,
            "priority": ev.priority,
        },
        "sources": sources,
        "history": [
            {"event_id": h.id, "type": h.type, "detected_at": to_utc_iso(h.detected_at)}
            for h in history
        ],
        "actions": actions,
        "matched_by": notif.matched_by or [],
    }


@router.patch("/{notification_id}")
def patch_notification(
    notification_id: str,
    body: NotificationPatch,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    notif = db.query(Notification).filter(Notification.id == notification_id).first()
    if not notif:
        raise ApiException(404, "not_found", "Notificación no encontrada.")
    if notif.user_id != user.id:
        raise ApiException(403, "forbidden", "No tienes permiso para modificar esta notificación.")
    notif.read_at = utcnow() if body.read else None
    db.commit()
    return {"id": notif.id, "read_at": to_utc_iso(notif.read_at)}
