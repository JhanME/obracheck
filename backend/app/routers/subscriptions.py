from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException, get_current_user
from app.models import Snapshot, Subscription, User, Work, utcnow
from app.routers.works import work_summary_dict
from app.schemas import SubscriptionUpdate
from app.utils import to_utc_iso

router = APIRouter(tags=["Suscripciones y Seguimiento"])


def _sub_to_dict(sub: Subscription) -> dict:
    return {
        "id": sub.id,
        "enabled": sub.enabled,
        "follow_enabled": sub.follow_enabled,
        "work_ids": sub.work_ids or [],
        "radius_enabled": sub.radius_enabled,
        "center": sub.center,
        "radius_km": sub.radius_km,
        "districts_enabled": sub.districts_enabled,
        "districts": sub.districts or [],
        "categories": sub.categories or [],
        "priority_filter": sub.priority_filter,
        "channels": sub.channels or [],
        "frequency": sub.frequency,
        "updated_at": to_utc_iso(sub.updated_at),
    }


@router.get("/me/subscription")
def get_subscription(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    sub = db.query(Subscription).filter(Subscription.user_id == user.id).first()
    return _sub_to_dict(sub)


@router.put("/me/subscription")
def update_subscription(
    body: SubscriptionUpdate,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    sub = db.query(Subscription).filter(Subscription.user_id == user.id).first()
    sub.enabled = body.enabled
    sub.follow_enabled = body.follow_enabled
    sub.work_ids = body.work_ids
    sub.radius_enabled = body.radius_enabled
    sub.center = body.center.model_dump() if body.center else None
    sub.radius_km = body.radius_km
    sub.districts_enabled = body.districts_enabled
    sub.districts = body.districts
    sub.categories = body.categories
    sub.priority_filter = body.priority_filter
    sub.channels = body.channels
    sub.frequency = body.frequency
    sub.updated_at = utcnow()
    db.commit()
    db.refresh(sub)
    return _sub_to_dict(sub)


@router.post("/works/{work_id}/follow")
def follow_work(
    work_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    work = db.query(Work).filter(Work.id == work_id).first()
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")
    sub = db.query(Subscription).filter(Subscription.user_id == user.id).first()
    work_ids = list(sub.work_ids or [])
    if work_id not in work_ids:
        work_ids.append(work_id)
        sub.work_ids = work_ids
        sub.updated_at = utcnow()
        db.commit()
    return {"work_id": work_id, "following": True}


@router.delete("/works/{work_id}/follow")
def unfollow_work(
    work_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    sub = db.query(Subscription).filter(Subscription.user_id == user.id).first()
    work_ids = [wid for wid in (sub.work_ids or []) if wid != work_id]
    sub.work_ids = work_ids
    sub.updated_at = utcnow()
    db.commit()
    return {"work_id": work_id, "following": False}


@router.get("/me/followed-works")
def list_followed_works(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    sub = db.query(Subscription).filter(Subscription.user_id == user.id).first()
    ids = sub.work_ids or []
    if not ids:
        return {"items": []}
    works = db.query(Work).filter(Work.id.in_(ids)).all()
    items = []
    for w in works:
        snap = (
            db.query(Snapshot)
            .filter(Snapshot.work_id == w.id)
            .order_by(Snapshot.observed_at.desc())
            .first()
        )
        items.append(work_summary_dict(w, snap))
    return {"items": items}
