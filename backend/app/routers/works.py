import base64
import json
import math
from datetime import date, timezone
from typing import Annotated

from fastapi import APIRouter, Depends, Query
from sqlalchemy import and_, case, func, or_
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException, get_current_user, get_optional_user
from app.enums import GeoQuality, WorkStatus
from app.services.work_index import LOCATION_NOTES
from app.models import Event, Evidence, Snapshot, Source, Subscription, User, Work
from app.schemas import ChatRequest
from app.utils import calc_time_elapsed_pct, haversine_km, normalize_text, to_utc_iso

router = APIRouter(prefix="/works", tags=["Obras"])


def _latest_snapshot(db: Session, work: Work) -> Snapshot | None:
    if work.current_snapshot_id:
        snap = db.get(Snapshot, work.current_snapshot_id)
        if snap:
            return snap
    return (
        db.query(Snapshot)
        .filter(Snapshot.work_id == work.id)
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


def work_summary_dict(work: Work, distance_km: float | None = None) -> dict:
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
        "location_source": work.location_source,
        "status": work.current_status or WorkStatus.DESCONOCIDO.value,
        "physical_planned": work.current_physical_planned,
        "physical_actual": work.current_physical_actual,
        "end_date": work.current_end_date.isoformat() if work.current_end_date else None,
        "last_updated_at": to_utc_iso(work.last_updated_at),
    }
    if distance_km is not None:
        d["distance_km"] = round(distance_km, 2)
    return d


def _apply_year_filter(query, year_from: int | None, year_to: int | None):
    """Obras cuyo periodo de ejecución [inicio, fin] se cruza con [year_from, year_to].

    Sin fecha de fin: si la obra no está culminada se considera vigente (abierta hacia adelante).
    Obras no culminadas sin ninguna fecha se incluyen (son vigentes y no se deben ocultar).
    """
    if year_from is None and year_to is None:
        return query
    if year_from is not None and year_to is not None and year_from > year_to:
        raise ApiException(422, "validation_error", "year_from no puede ser mayor que year_to.")
    lo = date(year_from or 1900, 1, 1)
    hi = date(year_to or 2999, 12, 31)
    not_done = or_(Work.current_status.is_(None), Work.current_status != WorkStatus.CULMINADA.value)
    start = func.coalesce(Snapshot.start_date, Work.current_end_date)
    end = case(
        (Work.current_end_date.is_not(None), Work.current_end_date),
        (not_done, date(9999, 12, 31)),
        else_=Snapshot.start_date,
    )
    no_dates = and_(Snapshot.start_date.is_(None), Work.current_end_date.is_(None))
    return query.outerjoin(Snapshot, Snapshot.id == Work.current_snapshot_id).filter(
        or_(and_(start <= hi, end >= lo), and_(no_dates, not_done))
    )


def _apply_common_filters(query, q: str | None, district: list[str] | None, status: list[str] | None,
                          year_from: int | None = None, year_to: int | None = None):
    query = _apply_year_filter(query, year_from, year_to)
    for token in normalize_text(q).split():
        query = query.filter(Work.search_text.contains(token, autoescape=True))

    dist_keys = [normalize_text(d) for d in (district or []) if normalize_text(d)]
    if dist_keys:
        query = query.filter(or_(*[Work.districts_norm.contains(f"|{k}|", autoescape=True) for k in dist_keys]))

    stat_set = [s for s in (status or []) if s]
    if stat_set:
        cond = Work.current_status.in_(stat_set)
        if WorkStatus.DESCONOCIDO.value in stat_set:
            cond = or_(cond, Work.current_status.is_(None))
        query = query.filter(cond)
    return query


def _bbox_around(lat: float, lon: float, radius_km: float) -> tuple[float, float, float, float]:
    dlat = radius_km / 111.0
    dlon = radius_km / max(1e-6, 111.32 * math.cos(math.radians(lat)))
    return lat - dlat, lat + dlat, lon - dlon, lon + dlon


def _apply_radius_prefilter(query, lat: float | None, lon: float | None, radius_km: float | None):
    if lat is None or lon is None or radius_km is None:
        return query
    min_lat, max_lat, min_lon, max_lon = _bbox_around(lat, lon, radius_km)
    return query.filter(
        Work.geo_quality == GeoQuality.VALID.value,
        Work.lat.between(min_lat, max_lat),
        Work.lon.between(min_lon, max_lon),
    )


def _distance(work: Work, lat: float | None, lon: float | None) -> float | None:
    if lat is None or lon is None:
        return None
    if work.geo_quality != GeoQuality.VALID.value or work.lat is None or work.lon is None:
        return None
    return haversine_km(lat, lon, work.lat, work.lon)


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


def _parse_bbox(bbox: str | None) -> tuple[float, float, float, float] | None:
    if not bbox:
        return None
    try:
        parts = [float(p) for p in bbox.split(",")]
    except ValueError:
        parts = []
    if len(parts) != 4:
        raise ApiException(400, "bad_request", "Formato de bbox inválido. Usa minLon,minLat,maxLon,maxLat.")
    return parts[0], parts[1], parts[2], parts[3]


@router.get("")
def list_works(
    q: str | None = None,
    district: Annotated[list[str] | None, Query()] = None,
    status: Annotated[list[str] | None, Query()] = None,
    year_from: int | None = Query(default=None, ge=1990, le=2100),
    year_to: int | None = Query(default=None, ge=1990, le=2100),
    lat: float | None = None,
    lon: float | None = None,
    radius_km: float | None = None,
    include_unlocated: bool = True,
    sort: str = "updated_at",
    limit: int = Query(default=50, ge=1, le=200),
    cursor: str | None = None,
    db: Session = Depends(get_db),
):
    query = _apply_common_filters(db.query(Work), q, district, status, year_from, year_to)
    if not include_unlocated:
        query = query.filter(Work.geo_quality == GeoQuality.VALID.value)
    query = _apply_radius_prefilter(query, lat, lon, radius_km)
    offset = _decode_cursor(cursor)

    has_point = lat is not None and lon is not None
    if has_point and (radius_km is not None or sort in ("distance", "relevance")):
        # Distancia exacta en Python sobre el conjunto ya acotado por SQL (bbox).
        rows = [(w, _distance(w, lat, lon)) for w in query.all()]
        if radius_km is not None:
            rows = [(w, d) for w, d in rows if d is not None and d <= radius_km]
        if sort in ("distance", "relevance"):
            rows.sort(key=lambda r: (r[1] is None, r[1] if r[1] is not None else 0.0))
        elif sort == "name":
            rows.sort(key=lambda r: r[0].name_normalized or "")
        else:
            rows.sort(key=lambda r: _aware_ts(r[0]), reverse=True)
        total = len(rows)
        page = rows[offset : offset + limit]
    else:
        total = query.order_by(None).count()
        if sort == "name":
            query = query.order_by(Work.name_normalized.asc(), Work.id)
        else:
            query = query.order_by(Work.last_updated_at.desc(), Work.id)
        page = [(w, _distance(w, lat, lon)) for w in query.offset(offset).limit(limit).all()]

    next_cursor = _encode_cursor(offset + limit) if (offset + limit) < total else None
    return {
        "items": [work_summary_dict(w, d) for w, d in page],
        "next_cursor": next_cursor,
        "total": total,
    }


def _aware_ts(work: Work):
    ts = work.last_updated_at or work.first_seen_at
    return ts if ts is None or ts.tzinfo else ts.replace(tzinfo=timezone.utc)


MAP_MAX_ITEMS = 5000


@router.get("/map")
def works_map(
    q: str | None = None,
    district: Annotated[list[str] | None, Query()] = None,
    status: Annotated[list[str] | None, Query()] = None,
    year_from: int | None = Query(default=None, ge=1990, le=2100),
    year_to: int | None = Query(default=None, ge=1990, le=2100),
    lat: float | None = None,
    lon: float | None = None,
    radius_km: float | None = None,
    bbox: str | None = None,
    db: Session = Depends(get_db),
):
    bbox_vals = _parse_bbox(bbox)
    filtered = _apply_common_filters(db.query(Work), q, district, status, year_from, year_to)
    excluded_unlocated = filtered.filter(Work.geo_quality != GeoQuality.VALID.value).order_by(None).count()

    query = filtered.filter(
        Work.geo_quality == GeoQuality.VALID.value, Work.lat.isnot(None), Work.lon.isnot(None)
    )
    query = _apply_radius_prefilter(query, lat, lon, radius_km)
    if bbox_vals:
        min_lon, min_lat, max_lon, max_lat = bbox_vals
        query = query.filter(Work.lon.between(min_lon, max_lon), Work.lat.between(min_lat, max_lat))

    rows = query.with_entities(
        Work.id, Work.lat, Work.lon, Work.current_status, Work.name, Work.location_source
    ).all()
    if lat is not None and lon is not None and radius_km is not None:
        rows = [r for r in rows if haversine_km(lat, lon, r.lat, r.lon) <= radius_km]

    return {
        "items": [
            {
                "id": r.id,
                "lat": r.lat,
                "lon": r.lon,
                "status": r.current_status or WorkStatus.DESCONOCIDO.value,
                "name": r.name,
                "location_source": r.location_source,
            }
            for r in rows[:MAP_MAX_ITEMS]
        ],
        "excluded_unlocated": excluded_unlocated,
        "truncated": len(rows) > MAP_MAX_ITEMS,
    }


@router.get("/{work_id}")
def get_work(
    work_id: str,
    db: Session = Depends(get_db),
    user: User | None = Depends(get_optional_user),
):
    work = db.query(Work).filter(Work.id == work_id).first()
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")

    snap = _latest_snapshot(db, work)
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
    if work.reported_amount is not None:
        data_notes.append(
            "El monto reportado en INFOBRAS (reported_amount) no equivale al presupuesto inicial ni al monto contratado."
        )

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
        "location_source": work.location_source,
        "location_note": LOCATION_NOTES.get(work.location_source or ""),
        "status": snap.status if snap else "desconocido",
        "reported_amount": work.reported_amount,
        "details": work.extra or {},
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
    snap = _latest_snapshot(db, work)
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
