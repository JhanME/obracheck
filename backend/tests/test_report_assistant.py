import json
from datetime import date, datetime, timezone

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.database import Base, SessionLocal, engine
from app.main import app
from app.models import ControlReport, Evidence, Snapshot, Work
from app.services import report_channels as rc
from app.services.work_index import apply_snapshot_to_work, refresh_work_search_fields
from app.utils import normalize_text


@pytest.fixture(scope="module")
def client():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    with TestClient(app) as c:
        yield c


@pytest.fixture(scope="module")
def work_id(client) -> str:
    db = SessionLocal()
    try:
        w = Work(name="Construcción del estadio Prueba Denuncia", district="Chorrillos", cui="2341531",
                 entity="MUNICIPALIDAD DISTRITAL DE CHORRILLOS", geo_quality="valid", lat=-12.19, lon=-77.0,
                 location_source="investment", reported_amount=16769821.0, extra={"source_url": "https://infobras/x"})
        w.name_normalized = normalize_text(w.name)
        refresh_work_search_fields(w)
        db.add(w)
        db.flush()
        snap = Snapshot(work_id=w.id, status="paralizada", start_date=date(2013, 1, 1), end_date=date(2018, 1, 19),
                        source_id="src_test", hash="h_denuncia")
        db.add(snap)
        db.add(ControlReport(work_id=w.id, title="Informe de control", situation="Situación adversa",
                                 published_at=date(2025, 9, 1), source_id="src_cgr"))
        db.add(Evidence(id="ev_mia", work_id=w.id, user_id="u_demo", photo_key="a.jpg",
                        captured_at=datetime(2026, 12, 1, tzinfo=timezone.utc)))
        db.flush()
        apply_snapshot_to_work(w, snap)
        db.commit()
        return w.id
    finally:
        db.close()


def _no_gemma(monkeypatch):
    monkeypatch.setattr(rc, "server_model_available", lambda: False)


def test_catalog_matches_document(client):
    cat = client.get("/api/v1/catalogs/report-channels").json()
    ids = [c["id"] for c in cat["channels"]]
    assert ids == ["contraloria", "defensoria", "pcm", "libro_reclamaciones", "medios"]
    pcm = cat["channels"][2]
    assert pcm["url"] == "https://denuncias.servicios.gob.pe/"
    desc = next(f for f in pcm["fields"] if f["key"] == "descripcion")
    assert (desc["min_chars"], desc["max_chars"]) == (50, 4000)
    assert len(cat["channels"][4]["whatsapp"]) == 5


def test_recommends_and_prefills_without_personal_data(client, work_id, monkeypatch):
    _no_gemma(monkeypatch)
    d = client.post(f"/api/v1/works/{work_id}/report-assistant", json={"evidence_ids": ["ev_mia"]}).json()
    assert d["recommendations"][0]["channel_id"] == "contraloria" and d["recommendations"][0]["recommended"]
    assert any("paralizada" in r for r in d["recommendations"][0]["reasons"])
    f = {x["key"]: x for x in d["fields"]}
    assert f["entidad"]["value"] == "MUNICIPALIDAD DISTRITAL DE CHORRILLOS" and f["cui"]["value"] == "2341531"
    assert "16 769 821.00" in f["monto"]["value"] and "INFOBRAS" in f["monto"]["value"]
    assert f["dni"]["value"] is None and f["dni"]["filled_by"] == "ciudadano"  # nunca datos personales
    assert "1 foto" in f["evidencias"]["value"]
    assert set(d["missing_required"]) == {"dni", "nombres", "correo"}
    # PROPUESTA: opción múltiple con sugerencia, tipos de campo y texto para copiar
    assert f["tipo_denunciante"]["input_type"] == "choice" and f["tipo_denunciante"]["value"] == "Persona natural"
    assert [o["label"] for o in f["tipo_denunciante"]["options"]] == ["Persona natural", "Persona jurídica"]
    assert f["materia"]["input_type"] == "choice" and f["materia"]["value"] == "Obra paralizada o abandonada"
    assert f["descripcion"]["input_type"] == "textarea" and f["descripcion"]["status"] == "propuesta"
    assert f["dni"]["status"] == "pendiente" and f["correo"]["input_type"] == "email"
    txt = d["proposal"]["copy_text"]
    assert txt.startswith("PROPUESTA (verificar antes de presentar)")
    assert "Formulario oficial: https://denunciaweb2.contraloria.gob.pe/FormularioVirtual/" in txt
    assert "DNI (obligatorio): [completar]" in txt and "[opciones: Persona natural / Persona jurídica]" in txt
    assert d["entity"]["name"] == "MUNICIPALIDAD DISTRITAL DE CHORRILLOS" and d["entity"]["gob_pe_url"] is None
    assert d["entity"]["search_url"].startswith("https://www.gob.pe/busquedas?term=")
    assert d["draft_engine"] == "template" and "presentarse" not in d["disclaimer"]
    assert f["descripcion"]["value"].startswith("Me dirijo a ustedes respecto de la obra")


def test_citizen_text_changes_recommendation(client, work_id, monkeypatch):
    _no_gemma(monkeypatch)
    d = client.post(f"/api/v1/works/{work_id}/report-assistant",
                    json={"description": "Creo que hubo coimas en la licitación"}).json()
    assert "corrupcion" in d["detected_situations"] and d["channel"]["id"] == "pcm"
    d = client.post(f"/api/v1/works/{work_id}/report-assistant",
                    json={"situations": ["afecta_servicio"], "channel_id": "defensoria"}).json()
    f = {x["key"]: x for x in d["fields"]}
    assert f["derecho_afectado"]["value"] == "Acceso a servicios públicos esenciales"
    assert f["institucion"]["value"] == "MUNICIPALIDAD DISTRITAL DE CHORRILLOS"


def test_gemma_draft_validated(client, work_id, monkeypatch):
    monkeypatch.setattr(rc, "server_model_available", lambda: True)
    good = {"descripcion": "Presento esta denuncia por presuntos actos de corrupción en la obra del estadio, cuyo plazo "
                           "venció en 2018 según las fuentes oficiales. Solicito que se investigue."}
    monkeypatch.setattr(rc, "call_server_model", lambda p: json.dumps([good]))  # Gemma a veces envuelve en lista
    d = client.post(f"/api/v1/works/{work_id}/report-assistant", json={"channel_id": "pcm"}).json()
    assert d["draft_engine"] == "server"
    assert next(x for x in d["fields"] if x["key"] == "descripcion")["value"] == good["descripcion"]

    bad = {"descripcion": "El alcalde cometió corrupción y robó el dinero de la obra del estadio de Chorrillos, todos lo saben."}
    monkeypatch.setattr(rc, "call_server_model", lambda p: json.dumps(bad))
    d = client.post(f"/api/v1/works/{work_id}/report-assistant", json={"channel_id": "pcm"}).json()
    assert d["draft_engine"] == "template" and d["fallback_reason"] == "forbidden_terms"


def test_validate_draft_rules():
    rules = {"allowed_years": {2018, 2026}, "allowed_percentages": {35.0}, "qualified_terms": set()}
    lim = (50, 1500)
    ok = "x" * 60
    assert rc.validate_draft({"descripcion": ok}, rules, lim)[1] is None
    assert rc.validate_draft({"descripcion": "corto"}, rules, lim)[1] == "too_short"
    assert rc.validate_draft({"descripcion": ok + " terminará en 2031"}, rules, lim)[1] == "unknown_year"
    assert rc.validate_draft({"descripcion": ok + " lleva 90% de avance"}, rules, lim)[1] == "unknown_percentage"
    assert rc.validate_draft({"descripcion": ok + " presuntos actos de corrupción"}, rules, lim)[1] == "forbidden_terms"
    pcm_rules = {**rules, "qualified_terms": {"corrupcion", "inconducta"}}
    assert rc.validate_draft({"descripcion": ok + " presuntos actos de corrupción"}, pcm_rules, lim)[1] is None
    assert rc.validate_draft({"descripcion": ok + " hubo corrupción"}, pcm_rules, lim)[1] == "forbidden_terms"


def test_errors(client, work_id):
    assert client.post("/api/v1/works/w_nada/report-assistant", json={}).status_code == 404
    assert client.post(f"/api/v1/works/{work_id}/report-assistant", json={"channel_id": "fbi"}).status_code == 422
    from app.deps import ensure_demo_user
    db = SessionLocal()
    ensure_demo_user(db, "u_otro", "otro@correo.com", "Otro")
    db.add(Evidence(id="ev_ajena", work_id=work_id, user_id="u_otro", photo_key="b.jpg",
                    captured_at=datetime(2026, 12, 1, tzinfo=timezone.utc)))
    db.commit()
    db.close()
    r = client.post(f"/api/v1/works/{work_id}/report-assistant", json={"evidence_ids": ["ev_ajena"]})
    assert r.status_code == 403


def test_humanize_days():
    assert rc.humanize_days(10) == "10 días"
    assert rc.humanize_days(200) == "6 meses"
    assert rc.humanize_days(3249) == "9 años"


def test_entity_link_resolution(monkeypatch):
    s = rc.get_settings()
    monkeypatch.setattr(s, "entity_lookup_enabled", True)
    rc._ENTITY_CACHE.clear()
    payload = {"data": {"attributes": {"results": [
        {"searchable_type": "Page", "url": '<a href="/123-otra">Otra cosa</a>'},
        {"searchable_type": "Institution", "url": '<a class="x" href="/munipueblolibre">Municipalidad Distrital de Pueblo Libre - MDPL</a>'},
        {"searchable_type": "Institution", "url": '<a class="x" href="/munichorrillos">Municipalidad Distrital de Chorrillos - MDCH</a>'},
    ]}}}

    class Resp:
        def raise_for_status(self):
            pass

        def json(self):
            return payload

    class Client:
        def __init__(self, *a, **k):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *a):
            pass

        def get(self, *a, **k):
            return Resp()
    monkeypatch.setattr(rc.httpx, "Client", Client)
    assert rc.resolve_entity_url("MUNICIPALIDAD DISTRITAL DE CHORRILLOS") == "https://www.gob.pe/munichorrillos"
    assert rc.resolve_entity_url("MUNICIPALIDAD DISTRITAL DE ATE") is None  # sin coincidencia exacta: no adivina
