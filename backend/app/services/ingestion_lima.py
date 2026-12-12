"""Ingesta del dataset curado `data/obras_lima` (INFOBRAS + GeoInvierte + CGR + SEACE).

Se detecta por columnas y admite tres archivos, que se cargan por separado y en este orden:

- obras_publicas_lima.csv  -> Work + Snapshot (una obra por id_obra_interno)
- contratos.csv            -> Document (contrato) + Extension (fin actualizado > fin inicial)
- informes_contraloria.csv -> ControlReport (uno por obra e informe)

Reglas del dataset (ver su README) que se respetan aquí:
- La obra no trae coordenada propia; se usa el punto de la inversión (GeoInvierte) marcado con
  location_source="investment" y una nota de ubicación aproximada.
- monto_obra no es presupuesto: se guarda aparte (Work.reported_amount); el snapshot no lo usa.
- avance_financiero_inversion es de la inversión, no de la obra: no se usa como avance.
- Fechas parciales (AAAA o AAAA-MM) se guardan como null, nunca se inventa el día.
- La primera carga es la línea base: no genera alertas (A01 masivas para 11 mil obras).
"""

import hashlib
import re
import statistics
from datetime import date, datetime, timezone

import pandas as pd
from sqlalchemy.orm import Session

from app.enums import LIMA_DISTRICTS, GeoQuality
from app.models import ControlReport, Document, Extension, Ingestion, Snapshot, Source, Work, gen_id, utcnow
from app.services.event_engine import evaluate_snapshot_transition
from app.services.ingestion import _clean_str, _parse_float, _snapshot_hash, map_status
from app.services.work_index import apply_snapshot_to_work, refresh_work_search_fields, split_districts
from app.utils import haversine_km, normalize_text, validate_geo

DOUBTFUL_KM = 15.0
SQL_CHUNK = 500

KIND_COLUMNS = {
    "obras": {"id_obra_interno", "codigo_infobras", "nombre", "estado_normalizado"},
    "contratos": {"id_obra_interno", "numero_contrato", "codigo_contrato", "fecha_fin_actualizada"},
    "informes": {"id_obra_interno", "numero_informe", "titulo", "url_informe"},
}

SRC_GEOINVIERTE = {
    "id": "src_geoinvierte",
    "institution": "GeoInvierte – MEF (punto de la inversión)",
    "url": "https://ws.mineco.gob.pe/server/rest/services/cartografia_pip_georef_edicion_lectura/MapServer/0/query",
}
SRC_SEACE = {
    "id": "src_seace_contratos",
    "institution": "SEACE – Contratos de las entidades (OECE)",
    "url": "https://www.datosabiertos.gob.pe/dataset/contratos-de-las-entidades-organismo-especializado-para-las-contrataciones-p%C3%BAblicas",
}
SRC_CGR_CONTROL = {
    "id": "src_cgr_control",
    "institution": "Contraloría – Servicios de control a obras paralizadas",
    "url": "https://www.gob.pe/institucion/contraloria/informes-publicaciones/8147812-informe-de-obras-paralizadas-en-el-territorio-nacional-a-marzo-2026",
}

# Columna del CSV -> clave en Work.extra (solo se guardan las que traen dato).
EXTRA_COLUMNS = {
    "codigo_infobras": "codigo_infobras",
    "snip": "snip",
    "tipo_obra": "work_type",
    "subtipo": "work_subtype",
    "modalidad": "modality",
    "ejecutor": "executor",
    "contratista": "contractor",
    "ruc_ejecutor": "executor_ruc",
    "supervisor": "supervisor",
    "plazo_obra": "term_days",
    "estado_original": "status_original",
    "fuente_base": "base_source",
    "url_ficha": "source_url",
    "motivo_paralizacion": "stoppage_reason",
    "avance_fisico_cgr": "physical_progress_cgr",
    "periodo_avance_cgr": "physical_progress_cgr_period",
    "estado_inversion": "investment_status",
    "funcion": "investment_function",
}

_DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}")


def detect_kind(columns) -> str | None:
    cols = {str(c).strip() for c in columns}
    for kind, required in KIND_COLUMNS.items():
        if required <= cols:
            return kind
    return None


def _full_date(val: object) -> tuple[date | None, bool]:
    """Devuelve (fecha, es_parcial). Solo acepta AAAA-MM-DD; AAAA y AAAA-MM quedan en null."""
    s = _clean_str(val)
    if s is None:
        return None, False
    if not _DATE_RE.match(s):
        return None, True
    try:
        return date.fromisoformat(s[:10]), False
    except ValueError:
        return None, True


def _parse_instant(val: object) -> datetime:
    s = _clean_str(val)
    if s:
        try:
            dt = datetime.fromisoformat(s.replace("Z", "+00:00"))
            return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)
        except ValueError:
            pass
    return utcnow()


def _text(val: object, max_len: int) -> str | None:
    s = _clean_str(val)
    if s is None:
        return None
    s = " ".join(s.split())
    return s if len(s) <= max_len else s[: max_len - 1].rstrip() + "…"


def _stable_id(prefix: str, *parts: object, length: int = 24) -> str:
    digest = hashlib.sha1("|".join(str(p) for p in parts).encode("utf-8")).hexdigest()
    return f"{prefix}_{digest[:length]}"


def work_id_for(external_id: str) -> str:
    """Id estable: reconstruir la base conserva los ids que la app tenga guardados."""
    return f"w_{external_id.replace('-', '')[:24]}"


def _ensure_source(db: Session, known: set[str], src_id: str, institution: str, url: str | None,
                   fetched_at: datetime | None = None) -> str:
    if src_id not in known:
        if not db.get(Source, src_id):
            db.add(Source(id=src_id, institution=institution, url=url, fetched_at=fetched_at or utcnow()))
        known.add(src_id)
    return src_id


def _chunks(items: list, size: int = SQL_CHUNK):
    for i in range(0, len(items), size):
        yield items[i : i + size]


def _district_centroids(records: list[dict]) -> dict[str, tuple[float, float]]:
    """Mediana de los puntos de cada distrito (solo obras de un distrito, dentro de Perú)."""
    points: dict[str, list[tuple[float, float]]] = {}
    for r in records:
        districts = split_districts(r.get("distrito"))
        if len(districts) != 1:
            continue
        lat, lon = _parse_float(r.get("latitud_inversion")), _parse_float(r.get("longitud_inversion"))
        if validate_geo(lat, lon, None) != GeoQuality.VALID.value:
            continue
        points.setdefault(normalize_text(districts[0]), []).append((lat, lon))
    return {
        key: (statistics.median(p[0] for p in pts), statistics.median(p[1] for p in pts))
        for key, pts in points.items()
        if len(pts) >= 3
    }


def _geo_quality(lat: float | None, lon: float | None, districts: list[str],
                 centroids: dict[str, tuple[float, float]]) -> str:
    base = validate_geo(lat, lon, None)  # nulo, (0,0) o fuera de Perú -> invalid
    if base != GeoQuality.VALID.value:
        return base
    refs = []
    for d in districts:
        key = normalize_text(d)
        if key in centroids:
            refs.append(centroids[key])
        elif key in LIMA_DISTRICTS:
            refs.append((LIMA_DISTRICTS[key]["lat"], LIMA_DISTRICTS[key]["lon"]))
    if refs and min(haversine_km(lat, lon, rl, ro) for rl, ro in refs) > DOUBTFUL_KM:
        return GeoQuality.DOUBTFUL.value
    return GeoQuality.VALID.value


def _ingest_obras(db: Session, records: list[dict], ingestion: Ingestion) -> dict:
    existing: dict[str, Work] = {
        w.external_id: w for w in db.query(Work).filter(Work.external_id.isnot(None)).all()
    }
    baseline = not existing
    current_ids = [w.current_snapshot_id for w in existing.values() if w.current_snapshot_id]
    current_snaps: dict[str, Snapshot] = {}
    for chunk in _chunks(current_ids):
        for s in db.query(Snapshot).filter(Snapshot.id.in_(chunk)).all():
            current_snaps[s.id] = s

    centroids = _district_centroids(records)
    known_sources = {sid for (sid,) in db.query(Source.id).all()}
    seen: set[str] = set()

    stats = {
        "rows_total": len(records), "rows_valid": 0, "rows_rejected": 0,
        "works_created": 0, "works_updated": 0, "snapshots_created": 0, "snapshots_unchanged": 0,
        "events_detected": 0, "baseline": baseline, "dates_partial": 0,
        "geo": {GeoQuality.VALID.value: 0, GeoQuality.DOUBTFUL.value: 0, GeoQuality.INVALID.value: 0},
        "location_source": {"work": 0, "investment": 0, "none": 0},
        "rejections_sample": [],
    }
    to_evaluate: list[tuple[Work, Snapshot | None, Snapshot]] = []

    def reject(row_num: int, reason: str) -> None:
        stats["rows_rejected"] += 1
        if len(stats["rejections_sample"]) < 20:
            stats["rejections_sample"].append({"row": row_num, "reason": reason})

    for i, r in enumerate(records):
        row_num = i + 2
        ext = _clean_str(r.get("id_obra_interno"))
        name = _text(r.get("nombre"), 500)
        if not ext or not name:
            reject(row_num, "Falta id_obra_interno o nombre")
            continue
        if ext in seen:
            reject(row_num, f"id_obra_interno repetido: {ext}")
            continue
        seen.add(ext)

        districts = split_districts(r.get("distrito"))
        own_lat, own_lon = _parse_float(r.get("latitud")), _parse_float(r.get("longitud"))
        inv_lat, inv_lon = _parse_float(r.get("latitud_inversion")), _parse_float(r.get("longitud_inversion"))
        if own_lat is not None and own_lon is not None:
            lat, lon, loc_source = own_lat, own_lon, "work"
        elif inv_lat is not None and inv_lon is not None:
            lat, lon, loc_source = inv_lat, inv_lon, "investment"
        else:
            lat, lon, loc_source = None, None, None
        geo_q = _geo_quality(lat, lon, districts, centroids)
        stats["geo"][geo_q] += 1
        stats["location_source"][loc_source or "none"] += 1

        observed_at = _parse_instant(r.get("consulta_utc"))
        codigo = _clean_str(r.get("codigo_infobras"))
        base_source = _clean_str(r.get("fuente_base")) or "INFOBRAS"
        src_id = _ensure_source(
            db, known_sources,
            f"src_infobras_{codigo}" if codigo else "src_infobras",
            f"{base_source} – Contraloría (ficha de obra)",
            _clean_str(r.get("url_ficha")),
            observed_at,
        )
        field_sources = {"status": src_id, "start_date": src_id, "end_date": src_id, "physical_actual": src_id}
        if loc_source == "investment":
            field_sources["location"] = _ensure_source(
                db, known_sources, SRC_GEOINVIERTE["id"], SRC_GEOINVIERTE["institution"], SRC_GEOINVIERTE["url"]
            )

        extra = {key: _text(r.get(col), 300) for col, key in EXTRA_COLUMNS.items()}
        extra = {k: v for k, v in extra.items() if v is not None}

        work = existing.get(ext)
        prev = None
        if work is None:
            work = Work(
                id=work_id_for(ext),
                external_id=ext,
                first_seen_at=observed_at,
                last_updated_at=observed_at,
            )
            db.add(work)
            existing[ext] = work
            stats["works_created"] += 1
        else:
            prev = current_snaps.get(work.current_snapshot_id) if work.current_snapshot_id else None
            stats["works_updated"] += 1

        work.cui = _clean_str(r.get("cui"))
        work.name = name
        work.name_normalized = normalize_text(name)
        work.entity = _text(r.get("entidad_responsable"), 255)
        work.department = _clean_str(r.get("departamento"))
        work.province = _clean_str(r.get("provincia"))
        work.district = districts[0] if districts else None
        work.address = _text(r.get("direccion"), 500) or work.address
        work.lat, work.lon, work.geo_quality, work.location_source = lat, lon, geo_q, loc_source
        work.reported_amount = _parse_float(r.get("monto_obra"))
        work.extra = {**extra, "districts": districts} if len(districts) > 1 else extra
        refresh_work_search_fields(work, districts)

        start_date, p1 = _full_date(r.get("fecha_inicio"))
        end_date, p2 = _full_date(r.get("fecha_fin_reportada"))
        stats["dates_partial"] += int(p1) + int(p2)
        snap_data = {
            "status": map_status(_clean_str(r.get("estado_normalizado")) or _clean_str(r.get("estado_original"))),
            "budget_initial": _parse_float(r.get("presupuesto_inicial")),
            "budget_current": _parse_float(r.get("presupuesto_actualizado")),
            "start_date": start_date,
            "end_date": end_date,
            "original_end_date": None,
            "physical_planned": _parse_float(r.get("avance_fisico_programado")),
            "physical_actual": _parse_float(r.get("avance_fisico")),
            "financial_progress": _parse_float(r.get("avance_financiero")),
        }
        snap_hash = _snapshot_hash(snap_data)
        stats["rows_valid"] += 1

        if prev is not None and prev.hash == snap_hash:
            stats["snapshots_unchanged"] += 1
            continue

        snap = Snapshot(
            id=gen_id("s"),
            work_id=work.id,
            ingestion_id=ingestion.id,
            source_id=src_id,
            field_sources=field_sources,
            observed_at=observed_at,
            hash=snap_hash,
            **snap_data,
        )
        db.add(snap)
        apply_snapshot_to_work(work, snap)
        work.last_updated_at = observed_at
        stats["snapshots_created"] += 1
        if not baseline:
            to_evaluate.append((work, prev, snap))

    db.flush()
    for work, prev, snap in to_evaluate:
        stats["events_detected"] += len(evaluate_snapshot_transition(db, work, prev, snap))
    return stats


def _works_by_external_id(db: Session) -> dict[str, Work]:
    return {w.external_id: w for w in db.query(Work).filter(Work.external_id.isnot(None)).all()}


def _ingest_contratos(db: Session, records: list[dict]) -> dict:
    works = _works_by_external_id(db)
    known_sources = {sid for (sid,) in db.query(Source.id).all()}
    src_id = _ensure_source(db, known_sources, SRC_SEACE["id"], SRC_SEACE["institution"], SRC_SEACE["url"])
    doc_ids = {d for (d,) in db.query(Document.id).all()}
    ext_ids = {e for (e,) in db.query(Extension.id).all()}
    stats = {"rows_total": len(records), "rows_valid": 0, "rows_rejected": 0, "rows_unlinked": 0,
             "documents_created": 0, "extensions_created": 0, "rejections_sample": []}

    for r in records:
        work = works.get(_clean_str(r.get("id_obra_interno")) or "")
        if work is None:
            stats["rows_unlinked"] += 1  # candidato sin validar o de una obra no cargada
            continue
        stats["rows_valid"] += 1
        reg = _clean_str(r.get("id_registro")) or "|".join(str(r.get(k, "")) for k in ("codigo_contrato", "item", "numero_contrato"))
        numero = _clean_str(r.get("numero_contrato")) or _clean_str(r.get("codigo_contrato")) or "s/n"
        contractor = _clean_str(r.get("contratista"))

        doc_id = _stable_id("doc", work.id, reg)
        if doc_id not in doc_ids:
            published, _ = _full_date(r.get("fecha_publicacion"))
            if published is None:
                published, _ = _full_date(r.get("fecha_suscripcion"))
            db.add(Document(
                id=doc_id,
                work_id=work.id,
                title=_text(f"Contrato {numero}" + (f" – {contractor}" if contractor else ""), 255),
                type="contrato",
                url=_clean_str(r.get("url_contrato")) or _clean_str(r.get("url_fuente")),
                published_at=published,
                source_id=src_id,
            ))
            doc_ids.add(doc_id)
            stats["documents_created"] += 1

        code = _clean_str(r.get("codigo_contrato"))
        if code and not work.contract_id:
            work.contract_id = code[:64]
            refresh_work_search_fields(work)

        fin_ini, _ = _full_date(r.get("fecha_fin_inicial"))
        fin_act, _ = _full_date(r.get("fecha_fin_actualizada"))
        if fin_ini and fin_act and fin_act > fin_ini:
            ext_id = _stable_id("ext", work.id, reg, fin_act.isoformat())
            if ext_id not in ext_ids:
                db.add(Extension(
                    id=ext_id,
                    work_id=work.id,
                    days=(fin_act - fin_ini).days,
                    new_end_date=fin_act,
                    approved_at=None,  # el dataset no acredita cuándo se aprobó
                    reason="Fecha de fin actualizada en el contrato SEACE; fecha de aprobación no disponible.",
                    source_id=src_id,
                ))
                ext_ids.add(ext_id)
                stats["extensions_created"] += 1
    return stats


def _ingest_informes(db: Session, records: list[dict]) -> dict:
    works = _works_by_external_id(db)
    known_sources = {sid for (sid,) in db.query(Source.id).all()}
    src_id = _ensure_source(db, known_sources, SRC_CGR_CONTROL["id"], SRC_CGR_CONTROL["institution"], SRC_CGR_CONTROL["url"])
    cr_ids = {c for (c,) in db.query(ControlReport.id).all()}
    stats = {"rows_total": len(records), "rows_valid": 0, "rows_rejected": 0, "rows_unlinked": 0,
             "control_reports_created": 0, "rejections_sample": []}

    for r in records:
        work = works.get(_clean_str(r.get("id_obra_interno")) or "")
        if work is None:
            stats["rows_unlinked"] += 1
            continue
        stats["rows_valid"] += 1
        numero = _clean_str(r.get("numero_informe")) or _clean_str(r.get("id_registro")) or ""
        cr_id = _stable_id("cr", work.id, numero)
        if cr_id in cr_ids:
            continue  # el índice trae una fila por página del resumen: basta la primera
        situation = (
            _text(r.get("extracto_situaciones"), 1200)
            or _text(r.get("riesgos"), 1200)
            or _text(r.get("tipo_control"), 300)
            or "Ver el informe en la fuente."
        )
        published, _ = _full_date(r.get("fecha_informe"))
        db.add(ControlReport(
            id=cr_id,
            work_id=work.id,
            title=_text(r.get("titulo"), 255) or f"Informe de control {numero}".strip(),
            situation=situation,
            url=_clean_str(r.get("url_informe")) or _clean_str(r.get("url_resumen")),
            published_at=published,
            source_id=src_id,
        ))
        cr_ids.add(cr_id)
        stats["control_reports_created"] += 1
    return stats


def ingest_dataframe(db: Session, df: pd.DataFrame, kind: str, ingestion: Ingestion | None = None,
                     file_name: str = "obras_lima.csv", source_label: str = "obras_lima") -> Ingestion:
    if ingestion is None:
        ingestion = Ingestion(file_name=file_name, source_label=source_label, status="processing")
        db.add(ingestion)
        db.flush()
    df.columns = [str(c).strip() for c in df.columns]
    records = df.to_dict("records")
    if kind == "obras":
        stats = _ingest_obras(db, records, ingestion)
    elif kind == "contratos":
        stats = _ingest_contratos(db, records)
    elif kind == "informes":
        stats = _ingest_informes(db, records)
    else:
        raise ValueError(f"Tipo de archivo no soportado: {kind}")
    ingestion.status = "done"
    ingestion.stats = {"dataset": "obras_lima", "kind": kind, **stats}
    db.commit()
    return ingestion
