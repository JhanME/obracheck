from fastapi import APIRouter, Depends
from fastapi.responses import Response
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException, get_current_user
from app.enums import ReportStatus
from app.models import Analysis, Event, Evidence, Report, Snapshot, User, Work, utcnow
from app.schemas import ReportCreate, ReportPatch
from app.services.pdf_report import build_report_pdf
from app.utils import to_utc_iso

router = APIRouter(prefix="/reports", tags=["Reportes Ciudadanos"])

OFFICIAL_CHANNEL_URL = "https://www.gob.pe/9260-denunciar-presuntos-hechos-irregulares-ocurridos-en-entidades"


def _report_to_dict(r: Report) -> dict:
    return {
        "id": r.id,
        "work_id": r.work_id,
        "event_id": r.event_id,
        "analysis_id": r.analysis_id,
        "status": r.status,
        "evidence_ids": r.evidence_ids or [],
        "fields": r.fields or {},
        "official_channel_url": OFFICIAL_CHANNEL_URL,
        "generated_by": r.generated_by,
        "simulated": r.simulated,
        "created_at": to_utc_iso(r.created_at),
        "confirmed_at": to_utc_iso(r.confirmed_at),
    }


@router.post("", status_code=201)
def create_report(
    body: ReportCreate,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    work = db.query(Work).filter(Work.id == body.work_id).first()
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")

    snap = (
        db.query(Snapshot)
        .filter(Snapshot.work_id == work.id)
        .order_by(Snapshot.observed_at.desc())
        .first()
    )
    ev = db.query(Event).filter(Event.id == body.event_id).first() if body.event_id else None
    an = db.query(Analysis).filter(Analysis.id == body.analysis_id).first() if body.analysis_id else None
    evs = db.query(Evidence).filter(Evidence.id.in_(body.evidence_ids)).all() if body.evidence_ids else []

    for e in evs:
        if e.user_id != user.id:
            raise ApiException(403, "forbidden", "No puedes adjuntar evidencias de otro usuario.")

    facts = (ev.payload or {}).get("what_changed", "") if ev else ""
    if not facts and evs:
        facts = evs[0].notes or "Observación ciudadana registrada en campo."

    official_info = (
        f"Estado: {snap.status if snap else 'desconocido'}. "
        f"Plazo vigente: {snap.end_date.isoformat() if snap and snap.end_date else 'No disponible'}. "
        f"Avance físico real: {snap.physical_actual if snap and snap.physical_actual is not None else 'No disponible'}%."
    )

    destination = work.entity or "Entidad ejecutora responsable"
    if (ev and ev.type == "A07") or work.control_reports:
        destination = f"{destination} / Contraloría General de la República"

    fields = {
        "identification": f"Obra: {work.name}. CUI: {work.cui or 'No disponible'}. Entidad: {work.entity or 'No disponible'}. Ubicación: {work.address or work.district or 'No disponible'}.",
        "facts": facts or "Hechos pendientes de descripción por el ciudadano.",
        "official_information": official_info,
        "evidence": f"{len(evs)} fotografía(s) adjunta(s)." if evs else "Sin fotografías adjuntas.",
        "analysis": (an.summary if an and an.summary else ""),
        "request": "Solicito verificar la situación descrita y brindar información actualizada a la ciudadanía.",
        "destination": destination,
    }

    report = Report(
        user_id=user.id,
        work_id=work.id,
        event_id=body.event_id,
        analysis_id=body.analysis_id,
        evidence_ids=body.evidence_ids,
        fields=fields,
        status=ReportStatus.DRAFT.value,
        generated_by="template",
        simulated=bool((ev and ev.simulated) or (an and an.simulated)),
    )
    db.add(report)
    db.commit()
    db.refresh(report)
    return _report_to_dict(report)


@router.get("")
def list_reports(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    items = db.query(Report).filter(Report.user_id == user.id).order_by(Report.created_at.desc()).all()
    return {"items": [_report_to_dict(r) for r in items]}


def _get_own_report(db: Session, report_id: str, user: User) -> Report:
    r = db.query(Report).filter(Report.id == report_id).first()
    if not r:
        raise ApiException(404, "not_found", "Reporte no encontrado.")
    if r.user_id != user.id:
        raise ApiException(403, "forbidden", "No tienes permiso para acceder a este reporte.")
    return r


@router.get("/{report_id}")
def get_report(report_id: str, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return _report_to_dict(_get_own_report(db, report_id, user))


@router.patch("/{report_id}")
def patch_report(
    report_id: str,
    body: ReportPatch,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    r = _get_own_report(db, report_id, user)
    if r.status == ReportStatus.CONFIRMED.value:
        raise ApiException(409, "conflict", "No se puede editar un reporte ya confirmado.")
    if body.fields is not None:
        r.fields = {**(r.fields or {}), **body.fields}
    if body.evidence_ids is not None:
        r.evidence_ids = body.evidence_ids
    db.commit()
    db.refresh(r)
    return _report_to_dict(r)


@router.post("/{report_id}/confirm")
def confirm_report(report_id: str, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    r = _get_own_report(db, report_id, user)
    if r.status == ReportStatus.CONFIRMED.value:
        raise ApiException(409, "conflict", "El reporte ya fue confirmado.")
    r.status = ReportStatus.CONFIRMED.value
    r.confirmed_at = utcnow()
    db.commit()
    db.refresh(r)
    return _report_to_dict(r)


@router.get("/{report_id}/pdf")
def get_report_pdf(report_id: str, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    r = _get_own_report(db, report_id, user)
    if r.status != ReportStatus.CONFIRMED.value:
        raise ApiException(409, "conflict", "Debes confirmar el reporte antes de descargar el PDF.")
    work = db.query(Work).filter(Work.id == r.work_id).first()
    evs = db.query(Evidence).filter(Evidence.id.in_(r.evidence_ids or [])).all()
    pdf_bytes = build_report_pdf(r, work, evs)
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f'attachment; filename="reporte_{r.id}.pdf"'},
    )


@router.delete("/{report_id}", status_code=204)
def delete_report(report_id: str, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    r = _get_own_report(db, report_id, user)
    if r.status == ReportStatus.CONFIRMED.value:
        raise ApiException(409, "conflict", "No se puede eliminar un reporte confirmado.")
    db.delete(r)
    db.commit()
