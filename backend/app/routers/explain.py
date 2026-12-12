from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException
from app.models import Work
from app.services.explain import (
    INSTRUCTIONS,
    OUTPUT_SCHEMA,
    PROMPT_VERSION,
    build_context,
    build_prompt,
    context_hash,
    explain_on_server,
    template_explanation,
    validation_rules,
)

router = APIRouter(prefix="/works", tags=["Obras"])


def _get_work(db: Session, work_id: str) -> Work:
    work = db.get(Work, work_id)
    if not work:
        raise ApiException(404, "not_found", "Obra no encontrada.")
    return work


@router.get("/{work_id}/explain-context")
def get_explain_context(work_id: str, db: Session = Depends(get_db)):
    """Todo lo que el teléfono necesita para explicar la obra SIN conexión: guardarlo en caché.

    `prompt` se pasa tal cual a la Gemma local; su salida se valida con `validation`; si no pasa
    (o no hay modelo local), se muestra `template`.
    """
    ctx = build_context(db, _get_work(db, work_id))
    return {
        "work_id": work_id,
        "prompt_version": PROMPT_VERSION,
        "context_hash": context_hash(ctx),
        "context": ctx,
        "instructions": INSTRUCTIONS,
        "output_schema": OUTPUT_SCHEMA,
        "prompt": build_prompt(ctx),
        "validation": validation_rules(ctx),
        "template": template_explanation(ctx),
    }


@router.post("/{work_id}/explain")
def explain_work(work_id: str, db: Session = Depends(get_db)):
    """Explicación con la Gemma del servidor; si no está disponible responde la plantilla (engine=template)."""
    return explain_on_server(db, _get_work(db, work_id))
