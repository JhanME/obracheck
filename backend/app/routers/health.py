from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.config import get_settings
from app.database import get_db
from app.models import Ingestion
from app.services.explain import PROMPT_VERSION, server_model_available
from app.utils import to_utc_iso

router = APIRouter(tags=["Salud"])


@router.get("/health")
def health_check(db: Session = Depends(get_db)):
    settings = get_settings()
    latest_ing = db.query(Ingestion).order_by(Ingestion.created_at.desc()).first()
    gemma_available = bool(settings.gemma_api_key) or settings.gemma_simulated
    return {
        "status": "ok",
        "version": settings.app_version,
        "mode": settings.app_mode,
        "dataset_version": to_utc_iso(latest_ing.created_at) if latest_ing else None,
        "gemma_available": gemma_available,
        # "server" = Gemma real en el servidor; "template" = la app debe preferir su Gemma local.
        "explain_engine": "server" if server_model_available() else "template",
        "explain_prompt_version": PROMPT_VERSION,
    }
