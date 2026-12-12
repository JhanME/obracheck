"""Comandos de mantenimiento.

    python -m app.cli load-lima data/obras_lima [--purge-seed]

Carga, en orden, obras_publicas_lima.csv, contratos.csv e informes_contraloria.csv.
La primera carga es línea base (sin alertas); las siguientes generan eventos por cambios.
--purge-seed borra las obras ficticias del seed (y, en cascada, sus evidencias y alertas).
"""

import argparse
import json
import sys
import time
from pathlib import Path

import pandas as pd

from app.database import Base, SessionLocal, engine
from app.deps import ensure_demo_user
from app.migrations import add_missing_columns_and_indexes, backfill_work_fields
from app.models import Subscription, Work
from app.services.ingestion_lima import detect_kind, ingest_dataframe

LIMA_FILES = ("obras_publicas_lima.csv", "contratos.csv", "informes_contraloria.csv")


def _purge_seed(db) -> int:
    seed_ids = [wid for (wid,) in db.query(Work.id).filter(Work.external_id.is_(None)).all()]
    if not seed_ids:
        return 0
    for sub in db.query(Subscription).all():
        kept = [w for w in (sub.work_ids or []) if w not in seed_ids]
        if kept != (sub.work_ids or []):
            sub.work_ids = kept
    db.query(Work).filter(Work.id.in_(seed_ids)).delete(synchronize_session=False)
    db.commit()
    return len(seed_ids)


def load_lima(directory: Path, purge_seed: bool) -> int:
    Base.metadata.create_all(bind=engine)
    add_missing_columns_and_indexes(engine)
    db = SessionLocal()
    try:
        ensure_demo_user(db)
        backfill_work_fields(db)
        if purge_seed:
            print(f"Obras del seed eliminadas: {_purge_seed(db)}")
        for name in LIMA_FILES:
            path = directory / name
            if not path.exists():
                print(f"[omitido] {name}: no existe")
                continue
            t0 = time.perf_counter()
            df = pd.read_csv(path, dtype=str, keep_default_na=False, encoding="utf-8-sig")
            kind = detect_kind(df.columns)
            if kind is None:
                print(f"[error] {name}: columnas no reconocidas", file=sys.stderr)
                return 1
            ing = ingest_dataframe(db, df, kind, file_name=name, source_label="obras_lima")
            stats = {k: v for k, v in (ing.stats or {}).items() if k != "rejections_sample"}
            print(f"[ok] {name} ({kind}) en {time.perf_counter() - t0:.1f}s -> {json.dumps(stats, ensure_ascii=False)}")
        return 0
    finally:
        db.close()


def send_test_email(to: str) -> int:
    from app.services.email_delivery import build_test_email, is_valid_email, send_message, smtp_configured

    if not smtp_configured():
        print("SMTP no configurado (SMTP_HOST, SMTP_USER, SMTP_PASSWORD).")
        return 1
    if not is_valid_email(to):
        print("Correo destino no válido.")
        return 1
    try:
        send_message(build_test_email(to))
    except Exception as exc:
        print(f"Fallo el envío: {type(exc).__name__}")
        return 1
    print("Correo de prueba enviado.")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="python -m app.cli")
    sub = parser.add_subparsers(dest="command", required=True)
    p_load = sub.add_parser("load-lima", help="Cargar el dataset curado de obras de Lima")
    p_load.add_argument("directory", type=Path)
    p_load.add_argument("--purge-seed", action="store_true", help="Eliminar las obras ficticias del seed")
    p_mail = sub.add_parser("send-test-email", help="Enviar un correo de prueba con la configuración SMTP")
    p_mail.add_argument("to")
    args = parser.parse_args(argv)
    if args.command == "send-test-email":
        return send_test_email(args.to)
    if args.command == "load-lima":
        return load_lima(args.directory, args.purge_seed)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
