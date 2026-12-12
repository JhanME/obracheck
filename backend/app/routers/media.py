from fastapi import APIRouter, BackgroundTasks, Depends
from sqlalchemy.orm import Session

from app.config import get_settings
from app.database import SessionLocal, get_db
from app.deps import ApiException
from app.models import MediaMention, MediaSearch, Work, utcnow
from app.services.media import (
    NEWS_DISCLAIMER,
    SOCIAL_DISCLAIMER,
    _document_frequency,
    build_terms,
    needs_refresh,
    run_media_search,
)
from app.utils import to_utc_iso

router = APIRouter(prefix="/works", tags=["Obras"])

SOCIAL_REASON_LABELS = {
    "obra_paralizada": "La obra figura como paralizada.",
    "plazo_vencido": "El plazo vigente venció y la obra no figura como culminada.",
    "informe_de_control": "La obra tiene informes de control de la Contraloría.",
}


def _bg_search(work_id: str) -> None:
    db = SessionLocal()
    try:
        run_media_search(db, work_id)
    finally:
        db.close()


def _mention_dict(m: MediaMention) -> dict:
    d = {
        "id": m.id,
        "source_type": m.source_type,
        "source_name": m.source_name,
        "source_domain": m.source_domain,
        "title": m.title,
        "url": m.url,
        "image_url": m.image_url,
        "published_at": to_utc_iso(m.published_at),
        "relevance": m.relevance,
        "match_terms": m.match_terms or [],
        "contains_allegations": m.contains_allegations,
    }
    if m.kind == "social":
        d["snippet"] = m.snippet
        d["verified"] = False
    return d


@router.get("/{work_id}/media")
def get_work_media(work_id: str, background_tasks: BackgroundTasks, db: Session = Depends(get_db)):
    """Menciones en prensa/TV y, en casos extremos, redes (no verificadas).

    Respuesta inmediata con lo que haya en caché; si está vencida o nunca se buscó, encola la
    búsqueda y devuelve status "pending": el cliente vuelve a consultar cada 3 s (máx. ~30 s).
    """
    settings = get_settings()
    work = db.get(Work, work_id)
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")

    ms = db.get(MediaSearch, work_id)
    current_queries = build_terms(work, _document_frequency(db)).queries if ms is not None else None
    if settings.media_search_enabled and needs_refresh(ms, current_queries=current_queries):
        if ms is None:
            ms = MediaSearch(work_id=work_id)
            db.add(ms)
        ms.status = "pending"
        ms.started_at = utcnow()
        db.commit()
        background_tasks.add_task(_bg_search, work_id)

    mentions = (
        db.query(MediaMention)
        .filter(MediaMention.work_id == work_id)
        # A igual puntaje, primero las que tienen portada: la app destaca las 2 primeras con imagen.
        .order_by(MediaMention.score.desc(), MediaMention.image_url.is_(None), MediaMention.published_at.desc())
        .all()
    )
    social = [m for m in mentions if m.kind == "social"]
    status = "disabled" if not settings.media_search_enabled else (ms.status if ms else "pending")
    return {
        "work_id": work_id,
        "status": status,
        "searched_at": to_utc_iso(ms.searched_at) if ms else None,
        "search_terms": (ms.queries if ms else None) or [],
        "ai_checked": bool(ms and ms.ai_checked),
        "news": [_mention_dict(m) for m in mentions if m.kind == "news"],
        "news_disclaimer": NEWS_DISCLAIMER,
        "social": [_mention_dict(m) for m in social],
        "social_checked": bool(ms and ms.social_checked),
        "social_reason": SOCIAL_REASON_LABELS.get(ms.social_reason) if ms and ms.social_checked else None,
        "social_disclaimer": SOCIAL_DISCLAIMER if social else None,
    }
