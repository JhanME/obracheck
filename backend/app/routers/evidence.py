import json
from datetime import datetime, timezone
from uuid import uuid4

from fastapi import APIRouter, BackgroundTasks, Depends, File, Form, UploadFile
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session

from app.config import get_settings
from app.database import SessionLocal, get_db
from app.deps import ApiException, get_current_user
from app.enums import AnalysisStatus, GeoQuality, OBSERVATION_LABELS
from app.models import Analysis, Evidence, User, Work
from app.services.gemma import run_evidence_analysis
from app.utils import haversine_km, inspect_and_strip_exif, to_utc_iso

router = APIRouter(tags=["Verificación Multimodal"])

MAX_PHOTO_BYTES = 10 * 1024 * 1024  # 10 MB


def _evidence_to_dict(ev: Evidence) -> dict:
    return {
        "id": ev.id,
        "work_id": ev.work_id,
        "user_id": ev.user_id,
        "captured_at": to_utc_iso(ev.captured_at),
        "lat": ev.lat,
        "lon": ev.lon,
        "observations": ev.observations or [],
        "notes": ev.notes,
        "photo_subject": ev.photo_subject,
        "photo_url": f"/api/v1/evidence/{ev.id}/photo",
        "visibility": ev.visibility,
        "distance_to_work_m": ev.distance_to_work_m,
        "created_at": to_utc_iso(ev.created_at),
    }


@router.post("/evidence", status_code=201)
async def create_evidence(
    work_id: str = Form(...),
    photo: UploadFile = File(...),
    captured_at: str = Form(...),
    observations: str = Form(...),
    lat: float | None = Form(default=None),
    lon: float | None = Form(default=None),
    location_accuracy_m: float | None = Form(default=None),
    notes: str | None = Form(default=None),
    photo_subject: str | None = Form(default=None),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    work = db.query(Work).filter(Work.id == work_id).first()
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")

    if notes and len(notes) > 1000:
        raise ApiException(422, "validation_error", "Las notas no pueden superar los 1000 caracteres.", {"field": "notes"})

    try:
        obs_list = json.loads(observations)
        if not isinstance(obs_list, list) or not all(isinstance(x, str) for x in obs_list):
            raise ValueError()
    except ValueError:
        raise ApiException(422, "validation_error", "observations debe ser un JSON array de códigos.", {"field": "observations"})

    invalid_obs = [c for c in obs_list if c not in OBSERVATION_LABELS]
    if invalid_obs:
        raise ApiException(422, "validation_error", f"Códigos de observación inválidos: {invalid_obs}", {"field": "observations"})

    try:
        cap_dt = datetime.fromisoformat(captured_at.replace("Z", "+00:00"))
        if cap_dt.tzinfo is None:
            cap_dt = cap_dt.replace(tzinfo=timezone.utc)
    except ValueError:
        raise ApiException(422, "validation_error", "captured_at debe ser ISO-8601 UTC.", {"field": "captured_at"})

    raw_bytes = await photo.read()
    if len(raw_bytes) > MAX_PHOTO_BYTES:
        raise ApiException(413, "file_too_large", "La foto supera el límite de 10 MB.")

    try:
        clean_bytes, ext = inspect_and_strip_exif(raw_bytes)
    except Exception:
        raise ApiException(415, "unsupported_media_type", "Solo se permiten imágenes JPEG, PNG o WEBP válidas.")

    settings = get_settings()
    photo_key = f"{uuid4().hex}.{ext}"
    (settings.upload_path / photo_key).write_bytes(clean_bytes)

    dist_m = None
    if (
        lat is not None
        and lon is not None
        and work.geo_quality == GeoQuality.VALID.value
        and work.lat is not None
        and work.lon is not None
    ):
        dist_m = round(haversine_km(lat, lon, work.lat, work.lon) * 1000.0, 1)

    ev = Evidence(
        work_id=work.id,
        user_id=user.id,
        photo_key=photo_key,
        photo_subject=photo_subject,
        captured_at=cap_dt,
        lat=lat,
        lon=lon,
        location_accuracy_m=location_accuracy_m,
        observations=obs_list,
        notes=notes,
        visibility="private",
        distance_to_work_m=dist_m,
    )
    db.add(ev)
    db.commit()
    db.refresh(ev)
    return _evidence_to_dict(ev)


@router.get("/evidence")
def list_my_evidence(
    work_id: str | None = None,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    q = db.query(Evidence).filter(Evidence.user_id == user.id)
    if work_id:
        q = q.filter(Evidence.work_id == work_id)
    items = q.order_by(Evidence.created_at.desc()).all()
    return {"items": [_evidence_to_dict(e) for e in items]}


def _get_own_evidence(db: Session, evidence_id: str, user: User) -> Evidence:
    ev = db.query(Evidence).filter(Evidence.id == evidence_id).first()
    if not ev:
        raise ApiException(404, "not_found", "Evidencia no encontrada.")
    if ev.user_id != user.id:
        raise ApiException(403, "forbidden", "No tienes permiso para acceder a esta evidencia.")
    return ev


@router.get("/evidence/{evidence_id}")
def get_evidence(
    evidence_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    ev = _get_own_evidence(db, evidence_id, user)
    return _evidence_to_dict(ev)


@router.get("/evidence/{evidence_id}/photo")
def get_evidence_photo(
    evidence_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    ev = _get_own_evidence(db, evidence_id, user)
    settings = get_settings()
    path = settings.upload_path / ev.photo_key
    if not path.exists():
        raise ApiException(404, "not_found", "Archivo de imagen no encontrado.")
    return FileResponse(path)


@router.delete("/evidence/{evidence_id}", status_code=204)
def delete_evidence(
    evidence_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    ev = _get_own_evidence(db, evidence_id, user)
    settings = get_settings()
    path = settings.upload_path / ev.photo_key
    if path.exists():
        path.unlink(missing_ok=True)
    db.delete(ev)
    db.commit()


def _bg_run_analysis(analysis_id: str):
    db = SessionLocal()
    try:
        an = db.query(Analysis).filter(Analysis.id == analysis_id).first()
        if an:
            run_evidence_analysis(db, an)
    finally:
        db.close()


@router.post("/evidence/{evidence_id}/analyze", status_code=202)
def analyze_evidence(
    evidence_id: str,
    background_tasks: BackgroundTasks,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    ev = _get_own_evidence(db, evidence_id, user)
    existing = (
        db.query(Analysis)
        .filter(
            Analysis.evidence_id == ev.id,
            Analysis.status.in_([AnalysisStatus.PENDING.value, AnalysisStatus.RUNNING.value]),
        )
        .first()
    )
    if existing:
        return {"analysis_id": existing.id, "status": existing.status}

    an = Analysis(
        evidence_id=ev.id,
        work_id=ev.work_id,
        status=AnalysisStatus.PENDING.value,
        observations_used=list(ev.observations or []),
        notes_used=bool(ev.notes and ev.notes.strip()),
    )
    db.add(an)
    db.commit()
    db.refresh(an)

    background_tasks.add_task(_bg_run_analysis, an.id)
    return {"analysis_id": an.id, "status": an.status}


@router.get("/analyses/{analysis_id}")
def get_analysis(
    analysis_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    an = db.query(Analysis).filter(Analysis.id == analysis_id).first()
    if not an:
        raise ApiException(404, "not_found", "Análisis no encontrado.")
    ev = db.query(Evidence).filter(Evidence.id == an.evidence_id).first()
    if ev and ev.user_id != user.id:
        raise ApiException(403, "forbidden", "No tienes permiso para ver este análisis.")

    return {
        "id": an.id,
        "evidence_id": an.evidence_id,
        "work_id": an.work_id,
        "snapshot_id": an.snapshot_id,
        "status": an.status,
        "result": an.result,
        "summary": an.summary,
        "findings": an.findings or [],
        "limitations": an.limitations or [],
        "documented_causes": an.documented_causes or [],
        "possible_impacts": an.possible_impacts or [],
        "suggested_actions": an.suggested_actions or [],
        "priority_suggestion": an.priority_suggestion,
        "observations_used": an.observations_used or [],
        "notes_used": an.notes_used,
        "model_version": an.model_version,
        "simulated": an.simulated,
        "created_at": to_utc_iso(an.created_at),
        "completed_at": to_utc_iso(an.completed_at),
        "error": an.error,
    }
