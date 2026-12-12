import csv
import io
from datetime import timedelta

import pytest
from fastapi.testclient import TestClient

from app.config import get_settings
from app.database import Base, SessionLocal, engine
from app.main import app
from app.models import ControlReport, Document, Event, Extension, Work
from app.services.ingestion import ingest_csv_bytes, map_status
from app.services.ingestion_lima import work_id_for
from app.utils import lima_today

OBRAS_COLUMNS = [
    "id_obra_interno", "codigo_infobras", "nombre", "departamento", "provincia", "distrito", "ubigeo",
    "cui", "fuente_base", "estado_original", "estado_normalizado", "tipo_obra", "entidad_responsable",
    "contratista", "fecha_inicio", "fecha_fin_reportada", "plazo_obra", "monto_obra", "url_ficha",
    "consulta_utc", "latitud_inversion", "longitud_inversion", "avance_financiero_inversion",
    "latitud", "longitud", "avance_fisico", "presupuesto_inicial",
]

UUID_A = "11111111-1111-5111-8111-111111111111"
UUID_B = "22222222-2222-5222-8222-222222222222"
UUID_C = "33333333-3333-5333-8333-333333333333"
UUID_D = "44444444-4444-5444-8444-444444444444"
UUID_E = "55555555-5555-5555-8555-555555555555"
UUID_F = "66666666-6666-5666-8666-666666666666"


def _row(**kw) -> dict:
    base = {c: "" for c in OBRAS_COLUMNS}
    base.update({
        "departamento": "Lima", "provincia": "Lima", "fuente_base": "INFOBRAS",
        "consulta_utc": "2026-12-12T17:10:22.461487+00:00",
    })
    base.update(kw)
    return base


def _csv(rows: list[dict], columns: list[str]) -> bytes:
    buf = io.StringIO()
    w = csv.DictWriter(buf, fieldnames=columns)
    w.writeheader()
    w.writerows(rows)
    return buf.getvalue().encode("utf-8")


def _obras_rows(status_a: str = "En ejecución") -> list[dict]:
    end_soon = (lima_today() + timedelta(days=5)).isoformat()
    return [
        _row(id_obra_interno=UUID_A, codigo_infobras="9001", nombre="MEJORAMIENTO DE PISTAS EN LINCE PRUEBA",
             distrito="Lince", cui="7000001", estado_original=status_a, estado_normalizado=status_a,
             entidad_responsable="MUNICIPALIDAD DISTRITAL DE LINCE", fecha_inicio="2026-01-10",
             fecha_fin_reportada=end_soon, monto_obra="1500000.50",
             url_ficha="https://infobras.contraloria.gob.pe/InfobrasWeb/Mapa/Sumario?ObraId=9001",
             latitud_inversion="-12.0840", longitud_inversion="-77.0360", avance_financiero_inversion="80.5"),
        _row(id_obra_interno=UUID_B, codigo_infobras="9002", nombre="CONSTRUCCION DE LOSA EN LINCE PRUEBA",
             distrito="Lince", estado_original="Sin Ejecución", estado_normalizado="No iniciada",
             fecha_inicio="2026-05", latitud_inversion="-12.0850", longitud_inversion="-77.0350"),
        _row(id_obra_interno=UUID_C, codigo_infobras="9003", nombre="PARQUE EN LINCE PRUEBA",
             distrito="Lince", estado_original="Finalizado", estado_normalizado="Culminada",
             latitud_inversion="-12.0860", longitud_inversion="-77.0340"),
        # Punto a ~40 km del resto de Lince -> dudoso, fuera del mapa
        _row(id_obra_interno=UUID_D, codigo_infobras="9004", nombre="OBRA DUDOSA LINCE PRUEBA",
             distrito="Lince", estado_original="Finalizado", estado_normalizado="Culminada",
             latitud_inversion="-12.4500", longitud_inversion="-77.0300"),
        # Sin coordenadas -> invalid, solo búsqueda
        _row(id_obra_interno=UUID_E, codigo_infobras="9005", nombre="OBRA SIN PUNTO PRUEBA",
             distrito="Lince", estado_original="En Liquidación", estado_normalizado="En liquidación"),
        # Multidistrital
        _row(id_obra_interno=UUID_F, codigo_infobras="9006", nombre="COLECTOR MULTIDISTRITAL PRUEBA",
             distrito="Lince|San Isidro", estado_original="Paralizada", estado_normalizado="Paralizada",
             latitud_inversion="-12.0900", longitud_inversion="-77.0330"),
    ]


@pytest.fixture(scope="module")
def client():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    with TestClient(app) as c:
        yield c


def test_map_status_handles_negations_and_infobras_labels():
    assert map_status("Sin Ejecución") == "por_iniciar"
    assert map_status("No iniciada") == "por_iniciar"
    assert map_status("En Ejecución") == "en_ejecucion"
    assert map_status("En Recepción") == "culminada"
    assert map_status("En liquidación") == "culminada"
    assert map_status("Suspendida") == "paralizada"
    assert map_status("Finalizado") == "culminada"


def test_baseline_load_creates_works_without_alerts(client: TestClient):
    db = SessionLocal()
    try:
        events_before = db.query(Event).count()
        ing = ingest_csv_bytes(db, _csv(_obras_rows(), OBRAS_COLUMNS), "obras_publicas_lima.csv")
        stats = ing.stats
        assert stats["kind"] == "obras" and stats["baseline"] is True
        assert stats["works_created"] == 6 and stats["snapshots_created"] == 6
        assert stats["geo"] == {"valid": 4, "doubtful": 1, "invalid": 1}
        assert db.query(Event).count() == events_before  # línea base: sin A01 masivas

        a = db.get(Work, work_id_for(UUID_A))
        assert a.location_source == "investment"
        assert a.reported_amount == 1500000.50
        assert a.current_status == "en_ejecucion"
        b = db.get(Work, work_id_for(UUID_B))
        assert b.current_status == "por_iniciar"
        e = db.get(Work, work_id_for(UUID_E))
        assert e.geo_quality == "invalid" and e.location_source is None
    finally:
        db.close()


def test_api_exposes_location_source_and_keeps_nulls(client: TestClient):
    wid = work_id_for(UUID_A)
    det = client.get(f"/api/v1/works/{wid}").json()
    assert det["location_source"] == "investment"
    assert "aproximada" in det["location_note"].lower()
    assert det["reported_amount"] == 1500000.50
    snap = det["current_snapshot"]
    # monto_obra y avance financiero de la inversión NO se usan como presupuesto/avance de obra
    assert snap["budget_initial"] is None and snap["financial_progress"] is None
    assert snap["physical_actual"] is None
    assert det["details"]["source_url"].endswith("ObraId=9001")
    assert any(s["id"] == "src_geoinvierte" for s in det["sources"])

    partial = client.get(f"/api/v1/works/{work_id_for(UUID_B)}").json()
    assert partial["current_snapshot"]["start_date"] is None  # "2026-05" no inventa el día


def test_map_and_search_filters(client: TestClient):
    data = client.get("/api/v1/works/map?district=Lince").json()
    ids = {i["id"] for i in data["items"]}
    assert work_id_for(UUID_D) not in ids and work_id_for(UUID_E) not in ids
    assert data["excluded_unlocated"] == 2
    assert all(i["location_source"] == "investment" for i in data["items"])

    # Multidistrital aparece al filtrar por cualquiera de sus distritos
    r = client.get("/api/v1/works?district=San Isidro&q=prueba").json()
    assert [i["id"] for i in r["items"]] == [work_id_for(UUID_F)]

    # Búsqueda sin tildes y por varias palabras
    r = client.get("/api/v1/works?q=losa lince").json()
    assert r["total"] == 1

    r = client.get("/api/v1/works?status=por_iniciar&q=prueba").json()
    assert [i["id"] for i in r["items"]] == [work_id_for(UUID_B)]

    # Radio: 1 km alrededor de Lince no incluye el punto dudoso
    r = client.get("/api/v1/works?lat=-12.085&lon=-77.035&radius_km=1&q=prueba").json()
    assert work_id_for(UUID_D) not in {i["id"] for i in r["items"]}
    assert all(i["distance_km"] <= 1 for i in r["items"])

    # Paginación en SQL
    page1 = client.get("/api/v1/works?q=prueba&limit=4&sort=name").json()
    assert page1["total"] == 6 and len(page1["items"]) == 4 and page1["next_cursor"]
    page2 = client.get(f"/api/v1/works?q=prueba&limit=4&sort=name&cursor={page1['next_cursor']}").json()
    assert len(page2["items"]) == 2 and page2["next_cursor"] is None


def test_reload_is_idempotent_and_changes_raise_events(client: TestClient):
    db = SessionLocal()
    try:
        same = ingest_csv_bytes(db, _csv(_obras_rows(), OBRAS_COLUMNS), "obras_publicas_lima.csv")
        assert same.stats["baseline"] is False
        assert same.stats["snapshots_created"] == 0 and same.stats["snapshots_unchanged"] == 6

        changed = ingest_csv_bytes(db, _csv(_obras_rows(status_a="Paralizada"), OBRAS_COLUMNS), "obras_publicas_lima.csv")
        assert changed.stats["snapshots_created"] == 1
        types = {e.type for e in db.query(Event).filter(Event.work_id == work_id_for(UUID_A)).all()}
        assert "A03" in types
        assert db.get(Work, work_id_for(UUID_A)).current_status == "paralizada"
    finally:
        db.close()


def test_contracts_and_control_reports(client: TestClient):
    contratos_cols = ["id_obra_interno", "id_registro", "numero_contrato", "contratista", "codigo_contrato",
                      "item", "fecha_publicacion", "fecha_fin_inicial", "fecha_fin_actualizada", "url_contrato"]
    contratos = _csv([
        {"id_obra_interno": UUID_A, "id_registro": "r1", "numero_contrato": "CONTRATO N° 01-2026",
         "contratista": "CONSTRUCTORA X SAC", "codigo_contrato": "2026123", "item": "1",
         "fecha_publicacion": "2026-01-05", "fecha_fin_inicial": "2026-10-01",
         "fecha_fin_actualizada": "2026-12-31", "url_contrato": "https://example.org/c1"},
        {"id_obra_interno": "", "id_registro": "r2", "numero_contrato": "SIN VINCULO", "contratista": "",
         "codigo_contrato": "", "item": "", "fecha_publicacion": "", "fecha_fin_inicial": "",
         "fecha_fin_actualizada": "", "url_contrato": ""},
    ], contratos_cols)
    informes_cols = ["id_obra_interno", "id_registro", "numero_informe", "tipo_control", "titulo",
                     "url_informe", "url_resumen", "fecha_informe", "extracto_situaciones", "riesgos", "pagina"]
    informes = _csv([
        {"id_obra_interno": UUID_F, "id_registro": "i1", "numero_informe": "001-2026-OCI", "tipo_control": "Concurrente",
         "titulo": "Informe de control concurrente", "url_informe": "https://example.org/i1", "url_resumen": "",
         "fecha_informe": "2026-03", "extracto_situaciones": "Situación adversa en plazos.", "riesgos": "", "pagina": "1"},
        {"id_obra_interno": UUID_F, "id_registro": "i1", "numero_informe": "001-2026-OCI", "tipo_control": "Concurrente",
         "titulo": "Informe de control concurrente", "url_informe": "https://example.org/i1", "url_resumen": "",
         "fecha_informe": "2026-03", "extracto_situaciones": "Otra página.", "riesgos": "", "pagina": "2"},
    ], informes_cols)

    db = SessionLocal()
    try:
        ing_c = ingest_csv_bytes(db, contratos, "contratos.csv")
        assert ing_c.stats["kind"] == "contratos"
        assert ing_c.stats["documents_created"] == 1 and ing_c.stats["rows_unlinked"] == 1
        assert ing_c.stats["extensions_created"] == 1
        ing_i = ingest_csv_bytes(db, informes, "informes_contraloria.csv")
        assert ing_i.stats["control_reports_created"] == 1  # una fila por página -> un informe

        # Recargar no duplica
        ingest_csv_bytes(db, contratos, "contratos.csv")
        ingest_csv_bytes(db, informes, "informes_contraloria.csv")
        assert db.query(Document).filter(Document.work_id == work_id_for(UUID_A)).count() == 1
        assert db.query(Extension).filter(Extension.work_id == work_id_for(UUID_A)).count() == 1
        assert db.query(ControlReport).filter(ControlReport.work_id == work_id_for(UUID_F)).count() == 1
        assert db.get(Work, work_id_for(UUID_A)).contract_id == "2026123"
    finally:
        db.close()

    det = client.get(f"/api/v1/works/{work_id_for(UUID_F)}").json()
    assert det["control_reports"][0]["published_at"] is None  # "2026-03" es parcial
    assert client.get("/api/v1/works?q=2026123").json()["total"] == 1


def test_admin_ingestion_runs_in_background(client: TestClient):
    headers = {"X-Admin-Key": get_settings().admin_key}
    r = client.post(
        "/api/v1/admin/ingestions",
        headers=headers,
        files={"file": ("obras_publicas_lima.csv", _csv(_obras_rows(), OBRAS_COLUMNS), "text/csv")},
        data={"source_label": "obras_lima"},
    )
    assert r.status_code == 202 and r.json()["status"] == "processing"
    status = client.get(f"/api/v1/admin/ingestions/{r.json()['id']}", headers=headers).json()
    assert status["status"] == "done" and status["kind"] == "obras"


def test_user_header_ignored_unless_enabled(client: TestClient, monkeypatch):
    from app.config import Settings

    monkeypatch.setattr("app.deps.get_settings", lambda: Settings(allow_user_header=False))
    me = client.get("/api/v1/me", headers={"X-User-Id": "u_intruso"}).json()
    assert me["id"] == "u_demo"


def test_districts_catalog_includes_dataset_districts(client: TestClient):
    items = {i["name"]: i for i in client.get("/api/v1/catalogs/districts").json()["items"]}
    assert "Lince" in items  # no está en el catálogo curado: centro calculado
    assert items["Lince"]["center"]["lat"] == pytest.approx(-12.1, abs=0.2)
