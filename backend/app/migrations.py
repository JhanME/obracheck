"""Migración ligera al arrancar.

`Base.metadata.create_all` crea tablas nuevas pero no toca las existentes. Para que la base
ya desplegada (EC2) reciba las columnas e índices nuevos sin perder datos, aquí se añaden las
columnas que falten (todas las nuevas son opcionales) y los índices declarados en los modelos.
"""

from sqlalchemy import inspect, text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import Session

from app.database import Base


def add_missing_columns_and_indexes(engine: Engine) -> list[str]:
    applied: list[str] = []
    insp = inspect(engine)
    existing_tables = set(insp.get_table_names())
    with engine.begin() as conn:
        for table in Base.metadata.sorted_tables:
            if table.name not in existing_tables:
                continue
            present = {c["name"] for c in insp.get_columns(table.name)}
            for col in table.columns:
                if col.name in present:
                    continue
                if not col.nullable:
                    raise RuntimeError(
                        f"La columna obligatoria {table.name}.{col.name} no existe en la base; "
                        "requiere una migración manual."
                    )
                col_type = col.type.compile(dialect=engine.dialect)
                conn.execute(text(f'ALTER TABLE "{table.name}" ADD COLUMN "{col.name}" {col_type}'))
                applied.append(f"{table.name}.{col.name}")
    for table in Base.metadata.sorted_tables:
        for idx in table.indexes:
            idx.create(bind=engine, checkfirst=True)
    return applied


def backfill_work_fields(db: Session) -> int:
    """Rellena los campos derivados de obras cargadas antes de esta versión."""
    from app.models import Snapshot, Work
    from app.services.work_index import apply_snapshot_to_work, refresh_work_search_fields

    pending = db.query(Work).filter(Work.search_text.is_(None)).all()
    for work in pending:
        refresh_work_search_fields(work)
        if work.location_source is None and work.lat is not None and work.lon is not None:
            work.location_source = "work"
        if work.current_snapshot_id is None:
            latest = (
                db.query(Snapshot)
                .filter(Snapshot.work_id == work.id)
                .order_by(Snapshot.observed_at.desc())
                .first()
            )
            if latest:
                apply_snapshot_to_work(work, latest)
    if pending:
        db.commit()
    return len(pending)
