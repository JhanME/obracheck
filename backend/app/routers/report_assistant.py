from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException, get_current_user
from app.models import Evidence, User, Work
from app.services.report_channels import CHANNELS, build_assistant, catalog

router = APIRouter(tags=["Reportes Ciudadanos"])


class ReportAssistantRequest(BaseModel):
    channel_id: str | None = None  # null: usar el canal recomendado
    situations: list[str] = Field(default_factory=list, max_length=10)
    description: str | None = Field(default=None, max_length=2000)  # relato del ciudadano (sin datos personales)
    evidence_ids: list[str] = Field(default_factory=list, max_length=10)


@router.get("/catalogs/report-channels")
def get_report_channels():
    """Canales de denuncia/reclamo con sus campos, requisitos y contacto (fuente: docs/obracheck_denuncias.pdf)."""
    return catalog()


@router.post("/works/{work_id}/report-assistant")
def report_assistant(
    work_id: str,
    body: ReportAssistantRequest,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Recomienda el canal y prellena sus campos. No guarda nada ni presenta la denuncia."""
    work = db.get(Work, work_id)
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")
    if body.channel_id and body.channel_id not in CHANNELS:
        raise ApiException(422, "validation_error", "Canal no válido.", {"channel_id": list(CHANNELS)})
    evidences = db.query(Evidence).filter(Evidence.id.in_(body.evidence_ids)).all() if body.evidence_ids else []
    if any(e.user_id != user.id or e.work_id != work.id for e in evidences):
        raise ApiException(403, "forbidden", "Solo puedes adjuntar tus evidencias de esta obra.")
    return build_assistant(db, work, channel_id=body.channel_id, situations=body.situations,
                           citizen_text=body.description, evidences=evidences)
