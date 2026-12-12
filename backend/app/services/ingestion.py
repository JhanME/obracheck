import hashlib
import io
import json
import re
from datetime import date, datetime, timezone

import pandas as pd
from sqlalchemy.orm import Session

from app.enums import GeoQuality, WorkStatus
from app.models import Ingestion, Snapshot, Source, Work, utcnow
from app.services.event_engine import evaluate_snapshot_transition
from app.services.work_index import apply_snapshot_to_work, is_newer_or_equal, refresh_work_search_fields
from app.utils import normalize_text, validate_geo

NULL_TOKENS = {"", "-", "na", "n/a", "null", "none", "0000-00-00", "nan"}


def _clean_str(val: object) -> str | None:
    if val is None or (isinstance(val, float) and pd.isna(val)):
        return None
    s = str(val).strip()
    if s.lower() in NULL_TOKENS:
        return None
    return s


def _parse_float(val: object) -> float | None:
    s = _clean_str(val)
    if s is None:
        return None
    s = s.replace("S/", "").replace("s/", "").replace("%", "").replace(",", "").strip()
    try:
        return float(s)
    except ValueError:
        return None


def _parse_date(val: object) -> tuple[date | None, str | None]:
    s = _clean_str(val)
    if s is None:
        return None, None
    for fmt in ("%Y-%m-%d", "%d/%m/%Y", "%Y/%m/%d", "%d-%m-%Y"):
        try:
            return datetime.strptime(s, fmt).date(), None
        except ValueError:
            continue
    return None, f"Fecha inválida: '{s}'"


def _parse_datetime(val: object) -> datetime:
    d, _ = _parse_date(val)
    if d:
        return datetime(d.year, d.month, d.day, 5, 0, 0, tzinfo=timezone.utc)
    return utcnow()


STATUS_EXACT = {
    "en ejecucion": WorkStatus.EN_EJECUCION.value,
    "ejecucion": WorkStatus.EN_EJECUCION.value,
    "en proceso": WorkStatus.EN_EJECUCION.value,
    "paralizada": WorkStatus.PARALIZADA.value,
    "suspendida": WorkStatus.PARALIZADA.value,
    "culminada": WorkStatus.CULMINADA.value,
    "finalizado": WorkStatus.CULMINADA.value,
    "finalizada": WorkStatus.CULMINADA.value,
    "terminada": WorkStatus.CULMINADA.value,
    "liquidada": WorkStatus.CULMINADA.value,
    # INFOBRAS: recepción y liquidación ocurren con la obra físicamente terminada.
    "en recepcion": WorkStatus.CULMINADA.value,
    "en liquidacion": WorkStatus.CULMINADA.value,
    "por iniciar": WorkStatus.POR_INICIAR.value,
    "sin iniciar": WorkStatus.POR_INICIAR.value,
    "no iniciada": WorkStatus.POR_INICIAR.value,
    "sin ejecucion": WorkStatus.POR_INICIAR.value,
    "convocada": WorkStatus.POR_INICIAR.value,
}


def map_status(raw: str | None) -> str:
    if not raw:
        return WorkStatus.DESCONOCIDO.value
    n = normalize_text(raw)
    if n in STATUS_EXACT:
        return STATUS_EXACT[n]
    # Las negaciones van primero: "sin ejecución" contiene "ejecucion".
    if any(k in n for k in ("por iniciar", "sin iniciar", "no iniciada", "sin ejecucion", "convocada", "programada")):
        return WorkStatus.POR_INICIAR.value
    if any(k in n for k in ("paralizada", "suspendida", "detenida")):
        return WorkStatus.PARALIZADA.value
    if any(k in n for k in ("culminada", "finalizad", "terminada", "liquidad", "concluida", "recepcion")):
        return WorkStatus.CULMINADA.value
    if any(k in n for k in ("ejecucion", "proceso", "curso")):
        return WorkStatus.EN_EJECUCION.value
    return WorkStatus.DESCONOCIDO.value


def _snapshot_hash(data: dict) -> str:
    serialized = json.dumps(data, sort_keys=True, default=str)
    return hashlib.sha256(serialized.encode("utf-8")).hexdigest()


def _upsert_source(db: Session, institution: str | None, url: str | None, observed_at: datetime) -> str:
    inst = institution or "Fuente CSV"
    slug = re.sub(r"[^a-z0-9]+", "_", normalize_text(inst)).strip("_")[:32] or "csv"
    src_id = f"src_{slug}_{observed_at:%Y_%m}"
    src = db.query(Source).filter(Source.id == src_id).first()
    if not src:
        src = Source(
            id=src_id,
            institution=inst,
            url=url,
            published_at=observed_at,
            fetched_at=utcnow(),
        )
        db.add(src)
        db.flush()
    return src_id


def ingest_csv_bytes(
    db: Session,
    csv_bytes: bytes,
    file_name: str,
    source_label: str = "csv",
    ingestion_obj: Ingestion | None = None,
) -> Ingestion:
    if ingestion_obj is None:
        ingestion_obj = Ingestion(file_name=file_name, source_label=source_label, status="processing")
        db.add(ingestion_obj)
        db.flush()

    df = pd.read_csv(io.BytesIO(csv_bytes), dtype=str, keep_default_na=False, encoding="utf-8-sig")

    from app.services import ingestion_lima

    lima_kind = ingestion_lima.detect_kind(df.columns)
    if lima_kind:
        return ingestion_lima.ingest_dataframe(db, df, lima_kind, ingestion_obj)

    rows_total = len(df)
    rows_valid = 0
    rows_rejected = 0
    works_created = 0
    snapshots_created = 0
    events_detected = 0
    geo_counts = {GeoQuality.VALID.value: 0, GeoQuality.DOUBTFUL.value: 0, GeoQuality.INVALID.value: 0}
    rejections_sample: list[dict] = []

    for idx, row in df.iterrows():
        row_num = int(idx) + 2  # considerando encabezado
        name = _clean_str(row.get("nombre_obra"))
        if not name:
            rows_rejected += 1
            if len(rejections_sample) < 20:
                rejections_sample.append({"row": row_num, "reason": "Falta nombre_obra"})
            continue

        start_date, err_s = _parse_date(row.get("fecha_inicio"))
        end_date, err_e = _parse_date(row.get("fecha_fin_vigente"))
        orig_end_date, err_o = _parse_date(row.get("fecha_fin_original"))
        date_err = err_s or err_e or err_o
        if date_err:
            rows_rejected += 1
            if len(rejections_sample) < 20:
                rejections_sample.append({"row": row_num, "reason": date_err})
            continue

        cui = _clean_str(row.get("cui"))
        contract_id = _clean_str(row.get("codigo_contrato"))
        name_norm = normalize_text(name)
        district = _clean_str(row.get("distrito"))
        lat = _parse_float(row.get("latitud"))
        lon = _parse_float(row.get("longitud"))
        geo_q = validate_geo(lat, lon, district)
        geo_counts[geo_q] += 1

        # Buscar obra existente
        work = None
        if cui and contract_id:
            work = db.query(Work).filter(Work.cui == cui, Work.contract_id == contract_id).first()
        if not work and cui:
            work = db.query(Work).filter(Work.cui == cui, Work.name_normalized == name_norm).first()
        if not work:
            work = Work(
                cui=cui,
                contract_id=contract_id,
                name=name,
                name_normalized=name_norm,
                entity=_clean_str(row.get("entidad")),
                department=_clean_str(row.get("departamento")),
                province=_clean_str(row.get("provincia")),
                district=district,
                address=_clean_str(row.get("direccion")),
                lat=lat,
                lon=lon,
                geo_quality=geo_q,
            )
            if lat is not None and lon is not None:
                work.location_source = "work"
            refresh_work_search_fields(work)
            db.add(work)
            db.flush()
            works_created += 1
        else:
            work.entity = _clean_str(row.get("entidad")) or work.entity
            work.district = district or work.district
            work.address = _clean_str(row.get("direccion")) or work.address
            if lat is not None and lon is not None:
                work.lat = lat
                work.lon = lon
                work.geo_quality = geo_q
                work.location_source = "work"
            refresh_work_search_fields(work)

        observed_at = _parse_datetime(row.get("fecha_corte"))
        src_id = _upsert_source(
            db,
            _clean_str(row.get("fuente")),
            _clean_str(row.get("url_fuente")),
            observed_at,
        )

        status = map_status(_clean_str(row.get("estado")))
        budget_initial = _parse_float(row.get("monto_inicial"))
        budget_current = _parse_float(row.get("monto_vigente"))
        physical_planned = _parse_float(row.get("avance_fisico_programado"))
        physical_actual = _parse_float(row.get("avance_fisico_real"))
        financial_progress = _parse_float(row.get("avance_financiero"))

        snap_data = {
            "status": status,
            "budget_initial": budget_initial,
            "budget_current": budget_current,
            "start_date": start_date,
            "end_date": end_date,
            "original_end_date": orig_end_date,
            "physical_planned": physical_planned,
            "physical_actual": physical_actual,
            "financial_progress": financial_progress,
        }
        snap_hash = _snapshot_hash(snap_data)

        prev_snap = (
            db.query(Snapshot)
            .filter(Snapshot.work_id == work.id)
            .order_by(Snapshot.observed_at.desc())
            .first()
        )

        rows_valid += 1

        if prev_snap and prev_snap.hash == snap_hash:
            continue

        cur_snap = Snapshot(
            work_id=work.id,
            ingestion_id=ingestion_obj.id,
            status=status,
            budget_initial=budget_initial,
            budget_current=budget_current,
            start_date=start_date,
            end_date=end_date,
            original_end_date=orig_end_date,
            physical_planned=physical_planned,
            physical_actual=physical_actual,
            financial_progress=financial_progress,
            source_id=src_id,
            field_sources={"status": src_id, "physical_actual": src_id, "budget_current": src_id},
            observed_at=observed_at,
            hash=snap_hash,
        )
        db.add(cur_snap)
        db.flush()
        if is_newer_or_equal(cur_snap, prev_snap):
            apply_snapshot_to_work(work, cur_snap)
        work.last_updated_at = observed_at
        snapshots_created += 1

        evs = evaluate_snapshot_transition(db, work, prev_snap, cur_snap)
        events_detected += len(evs)

    ingestion_obj.status = "done"
    ingestion_obj.stats = {
        "rows_total": rows_total,
        "rows_valid": rows_valid,
        "rows_rejected": rows_rejected,
        "works_created": works_created,
        "snapshots_created": snapshots_created,
        "events_detected": events_detected,
        "geo": geo_counts,
        "rejections_sample": rejections_sample,
    }
    db.commit()
    return ingestion_obj
