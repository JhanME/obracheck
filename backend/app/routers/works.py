import base64
import json
from typing import Annotated

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException, get_current_user, get_optional_user
from app.enums import GeoQuality
from app.models import Event, Evidence, Snapshot, Source, Subscription, User, Work
from app.schemas import ChatRequest
from app.utils import calc_time_elapsed_pct, haversine_km, normalize_text, to_utc_iso

router = APIRouter(prefix="/works", tags=["Obras"])


def _latest_snapshot(db: Session, work_id: str) -> Snapshot | None:
    return (
        db.query(Snapshot)
        .filter(Snapshot.work_id == work_id)
        .order_by(Snapshot.observed_at.desc())
        .first()
    )


def _snapshot_to_dict(snap: Snapshot) -> dict:
    return {
        "id": snap.id,
        "status": snap.status,
        "budget_initial": snap.budget_initial,
        "budget_current": snap.budget_current,
        "start_date": snap.start_date.isoformat() if snap.start_date else None,
        "end_date": snap.end_date.isoformat() if snap.end_date else None,
        "original_end_date": snap.original_end_date.isoformat() if snap.original_end_date else None,
        "physical_planned": snap.physical_planned,
        "physical_actual": snap.physical_actual,
        "financial_progress": snap.financial_progress,
        "source_id": snap.source_id,
        "observed_at": to_utc_iso(snap.observed_at),
    }


def work_summary_dict(work: Work, snap: Snapshot | None, distance_km: float | None = None) -> dict:
    d = {
        "id": work.id,
        "cui": work.cui,
        "contract_id": work.contract_id,
        "name": work.name,
        "entity": work.entity,
        "district": work.district,
        "lat": work.lat,
        "lon": work.lon,
        "geo_quality": work.geo_quality,
        "status": snap.status if snap else "desconocido",
        "physical_planned": snap.physical_planned if snap else None,
        "physical_actual": snap.physical_actual if snap else None,
        "end_date": snap.end_date.isoformat() if (snap and snap.end_date) else None,
        "last_updated_at": to_utc_iso(work.last_updated_at),
    }
    if distance_km is not None:
        d["distance_km"] = round(distance_km, 2)
    return d


def _filter_works(
    db: Session,
    q: str | None,
    district: list[str] | None,
    status: list[str] | None,
    lat: float | None,
    lon: float | None,
    radius_km: float | None,
    include_unlocated: bool = True,
):
    works = db.query(Work).all()
    q_norm = normalize_text(q)
    dist_set = {normalize_text(d) for d in (district or []) if d}
    stat_set = set(status or [])

    results: list[tuple[Work, Snapshot | None, float | None]] = []
    excluded_unlocated = 0

    for w in works:
        if q_norm:
            haystack = " ".join(
                [
                    w.name_normalized or "",
                    normalize_text(w.cui),
                    normalize_text(w.entity),
                    normalize_text(w.contract_id),
                ]
            )
            if q_norm not in haystack:
                continue

        if dist_set and normalize_text(w.district) not in dist_set:
            continue

        snap = _latest_snapshot(db, w.id)
        w_status = snap.status if snap else "desconocido"
        if stat_set and w_status not in stat_set:
            continue

        if w.geo_quality != GeoQuality.VALID.value:
            if not include_unlocated:
                excluded_unlocated += 1
                continue

        dist_km = None
        if lat is not None and lon is not None:
            if w.geo_quality == GeoQuality.VALID.value and w.lat is not None and w.lon is not None:
                dist_km = haversine_km(lat, lon, w.lat, w.lon)
                if radius_km is not None and dist_km > radius_km:
                    continue
            else:
                if radius_km is not None:
                    continue

        results.append((w, snap, dist_km))

    return results, excluded_unlocated


def _encode_cursor(offset: int) -> str:
    return base64.b64encode(json.dumps({"offset": offset}).encode()).decode()


def _decode_cursor(cursor: str | None) -> int:
    if not cursor:
        return 0
    try:
        data = json.loads(base64.b64decode(cursor.encode()).decode())
        return max(0, int(data.get("offset", 0)))
    except Exception:
        return 0


@router.get("")
def list_works(
    q: str | None = None,
    district: Annotated[list[str] | None, Query()] = None,
    status: Annotated[list[str] | None, Query()] = None,
    lat: float | None = None,
    lon: float | None = None,
    radius_km: float | None = None,
    include_unlocated: bool = True,
    sort: str = "updated_at",
    limit: int = Query(default=50, ge=1, le=200),
    cursor: str | None = None,
    db: Session = Depends(get_db),
):
    rows, _ = _filter_works(db, q, district, status, lat, lon, radius_km, include_unlocated)

    if sort == "distance" or (lat is not None and lon is not None and sort == "relevance"):
        rows.sort(key=lambda r: (r[2] is None, r[2] or 999999.0))
    elif sort == "name":
        rows.sort(key=lambda r: r[0].name_normalized)
    else:
        rows.sort(key=lambda r: r[0].last_updated_at or r[0].first_seen_at, reverse=True)

    offset = _decode_cursor(cursor)
    page = rows[offset : offset + limit]
    next_cursor = _encode_cursor(offset + limit) if (offset + limit) < len(rows) else None

    return {
        "items": [work_summary_dict(w, s, d) for w, s, d in page],
        "next_cursor": next_cursor,
        "total": len(rows),
    }


@router.get("/map")
def works_map(
    q: str | None = None,
    district: Annotated[list[str] | None, Query()] = None,
    status: Annotated[list[str] | None, Query()] = None,
    lat: float | None = None,
    lon: float | None = None,
    radius_km: float | None = None,
    bbox: str | None = None,
    db: Session = Depends(get_db),
):
    rows, excluded_unlocated = _filter_works(
        db, q, district, status, lat, lon, radius_km, include_unlocated=False
    )

    bbox_vals = None
    if bbox:
        try:
            parts = [float(p) for p in bbox.split(",")]
            if len(parts) == 4:
                bbox_vals = parts  # minLon, minLat, maxLon, maxLat
        except ValueError:
            raise ApiException(400, "bad_request", "Formato de bbox inválido. Usa minLon,minLat,maxLon,maxLat.")

    items = []
    for w, snap, _ in rows[:5000]:
        if w.lat is None or w.lon is None:
            continue
        if bbox_vals:
            min_lon, min_lat, max_lon, max_lat = bbox_vals
            if not (min_lon <= w.lon <= max_lon and min_lat <= w.lat <= max_lat):
                continue
        items.append(
            {
                "id": w.id,
                "lat": w.lat,
                "lon": w.lon,
                "status": snap.status if snap else "desconocido",
                "name": w.name,
            }
        )

    return {"items": items, "excluded_unlocated": excluded_unlocated}


@router.get("/{work_id}")
def get_work(
    work_id: str,
    db: Session = Depends(get_db),
    user: User | None = Depends(get_optional_user),
):
    work = db.query(Work).filter(Work.id == work_id).first()
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")

    snap = _latest_snapshot(db, work.id)
    source_ids = set()
    if snap:
        source_ids.add(snap.source_id)
        for sid in (snap.field_sources or {}).values():
            source_ids.add(sid)
    for ext in work.extensions:
        source_ids.add(ext.source_id)
    for inc in work.incidents:
        source_ids.add(inc.source_id)
    for doc in work.documents:
        source_ids.add(doc.source_id)
    for cr in work.control_reports:
        source_ids.add(cr.source_id)

    sources = db.query(Source).filter(Source.id.in_(source_ids)).all() if source_ids else []

    is_following = False
    if user:
        sub = db.query(Subscription).filter(Subscription.user_id == user.id).first()
        if sub and work.id in (sub.work_ids or []):
            is_following = True

    evidence_count = db.query(Evidence).filter(Evidence.work_id == work.id).count()
    open_events = db.query(Event).filter(Event.work_id == work.id).count()

    data_notes = []
    if snap and snap.physical_actual is None:
        data_notes.append("El avance físico real no está disponible en la fuente oficial consultada.")

    return {
        "id": work.id,
        "cui": work.cui,
        "contract_id": work.contract_id,
        "name": work.name,
        "entity": work.entity,
        "district": work.district,
        "address": work.address,
        "lat": work.lat,
        "lon": work.lon,
        "geo_quality": work.geo_quality,
        "status": snap.status if snap else "desconocido",
        "current_snapshot": _snapshot_to_dict(snap) if snap else None,
        "time_elapsed_pct": calc_time_elapsed_pct(snap.start_date, snap.end_date) if snap else None,
        "extensions": [
            {
                "id": e.id,
                "days": e.days,
                "approved_at": e.approved_at.isoformat() if e.approved_at else None,
                "reason": e.reason,
                "source_id": e.source_id,
            }
            for e in work.extensions
        ],
        "incidents": [
            {
                "id": i.id,
                "date": i.date.isoformat() if i.date else None,
                "type": i.type,
                "description": i.description,
                "source_id": i.source_id,
            }
            for i in work.incidents
        ],
        "documents": [
            {
                "id": d.id,
                "title": d.title,
                "type": d.type,
                "url": d.url,
                "published_at": d.published_at.isoformat() if d.published_at else None,
                "source_id": d.source_id,
            }
            for d in work.documents
        ],
        "control_reports": [
            {
                "id": c.id,
                "title": c.title,
                "situation": c.situation,
                "published_at": c.published_at.isoformat() if c.published_at else None,
                "url": c.url,
                "source_id": c.source_id,
            }
            for c in work.control_reports
        ],
        "sources": [
            {
                "id": s.id,
                "institution": s.institution,
                "url": s.url,
                "published_at": to_utc_iso(s.published_at),
                "fetched_at": to_utc_iso(s.fetched_at),
            }
            for s in sources
        ],
        "field_sources": snap.field_sources if snap else {},
        "data_notes": data_notes,
        "last_updated_at": to_utc_iso(work.last_updated_at),
        "is_following": is_following,
        "stats": {"evidence_count": evidence_count, "open_events": open_events},
    }


@router.get("/{work_id}/snapshots")
def get_work_snapshots(work_id: str, db: Session = Depends(get_db)):
    work = db.query(Work).filter(Work.id == work_id).first()
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")
    snaps = (
        db.query(Snapshot)
        .filter(Snapshot.work_id == work_id)
        .order_by(Snapshot.observed_at.desc())
        .all()
    )
    return {"items": [_snapshot_to_dict(s) for s in snaps]}


@router.get("/{work_id}/events")
def get_work_events(work_id: str, db: Session = Depends(get_db)):
    work = db.query(Work).filter(Work.id == work_id).first()
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")
    evs = (
        db.query(Event)
        .filter(Event.work_id == work_id)
        .order_by(Event.detected_at.desc())
        .all()
    )
    return {
        "items": [
            {
                "id": e.id,
                "type": e.type,
                "detected_at": to_utc_iso(e.detected_at),
                "summary": (e.payload or {}).get("what_changed", ""),
                "simulated": e.simulated,
            }
            for e in evs
        ]
    }


@router.post("/{work_id}/chat")
def chat_about_work(
    work_id: str,
    body: ChatRequest,
    db: Session = Depends(get_db),
    _user: User = Depends(get_current_user),
):
    work = db.query(Work).filter(Work.id == work_id).first()
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")
    snap = _latest_snapshot(db, work.id)
    src_ids = [snap.source_id] if snap else []
    missing = []
    if not work.incidents:
        missing.append("No hay incidencias registradas en el cuaderno de obra.")
    answer = (
        f"La obra '{work.name}' figura con estado '{snap.status if snap else 'desconocido'}' "
        f"y avance físico real de {snap.physical_actual if snap and snap.physical_actual is not None else 'No disponible'}%."
    )
    return {
        "answer": answer,
        "source_ids": src_ids,
        "missing_data": missing,
        "model_version": "mock",
    }
