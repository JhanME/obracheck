import json
from datetime import date

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.database import Base, SessionLocal, engine
from app.main import app
from app.models import ControlReport, Extension, Snapshot, Work
from app.services import explain
from app.services.explain import validate_explanation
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
        w = Work(name="Construcción de puente peatonal Prueba Explica", district="Comas",
                 entity="MUNICIPALIDAD DISTRITAL DE COMAS", geo_quality="valid", lat=-11.94, lon=-77.05,
                 location_source="investment", reported_amount=2500000.0,
                 extra={"status_original": "Paralizada", "work_type": "Transporte"})
        w.name_normalized = normalize_text(w.name)
        refresh_work_search_fields(w)
        db.add(w)
        db.flush()
        snap = Snapshot(work_id=w.id, status="paralizada", start_date=date(2025, 3, 1), end_date=date(2026, 6, 30),
                        physical_planned=80.0, physical_actual=35.5, source_id="src_test", hash="h_explain")
        db.add(snap)
        db.add(Extension(work_id=w.id, days=60, new_end_date=date(2026, 8, 29), source_id="src_test"))
        db.add(ControlReport(work_id=w.id, title="Informe de control concurrente", situation="Situación adversa en plazos.",
                             published_at=date(2026, 3, 15), source_id="src_cgr"))
        db.flush()
        apply_snapshot_to_work(w, snap)
        db.commit()
        return w.id
    finally:
        db.close()


def _settings(monkeypatch, **kw):
    s = Settings(**{"gemma_api_key": "", "gemma_simulated": True, **kw})
    monkeypatch.setattr("app.services.explain.get_settings", lambda: s)
    monkeypatch.setattr("app.routers.health.server_model_available", explain.server_model_available)
    return s


GOOD = {
    "summary": "Puente peatonal en Comas que figura como paralizado según la fuente oficial. Su plazo vigente era el 30/06/2026.",
    "key_points": ["Avance físico real: 35.5% frente a 80% programado.", "Tiene una ampliación de plazo hasta 2026."],
    "missing_data": ["Motivo oficial de la paralización"],
    "what_you_can_do": ["Seguir la obra.", "Verificarla con una foto.", "Pedir información a la entidad.", "Extra"],
}


def test_context_has_facts_and_offline_bundle(client, work_id):
    data = client.get(f"/api/v1/works/{work_id}/explain-context").json()
    ctx = data["context"]
    assert ctx["situacion"]["estado"] == "paralizada"
    assert ctx["situacion"]["avance_fisico_real_pct"] == 35.5
    assert ctx["ampliaciones"]["cantidad"] == 1 and ctx["control"]["informes_cantidad"] == 1
    assert ctx["ubicacion"]["aproximada"] is True
    assert "DATOS_OBRA" in data["prompt"] and data["prompt_version"] == "explain-v1"
    rules = data["validation"]
    assert 2025 in rules["allowed_years"] and 35.5 in rules["allowed_percentages"]
    # La plantilla incluida pasa las mismas reglas que se exigen al modelo
    out, reason = validate_explanation(data["template"], rules)
    assert reason is None and "paralizada" in out.summary


def test_validator_rejects_invented_or_accusatory_content(client, work_id):
    rules = client.get(f"/api/v1/works/{work_id}/explain-context").json()["validation"]
    out, reason = validate_explanation(json.dumps(GOOD), rules)
    assert reason is None and len(out.what_you_can_do) == 3  # recorta al máximo
    assert validate_explanation({**GOOD, "summary": "Obra paralizada por corrupción del alcalde."}, rules)[1] == "forbidden_terms"
    assert validate_explanation({**GOOD, "summary": "La obra terminará en 2031."}, rules)[1] == "unknown_year"
    assert validate_explanation({**GOOD, "key_points": ["Lleva 90% de avance."]}, rules)[1] == "unknown_percentage"
    assert validate_explanation("esto no es json", rules)[1] == "invalid_json"


def test_without_server_model_returns_template(client, work_id, monkeypatch):
    _settings(monkeypatch)
    assert client.get("/api/v1/health").json()["explain_engine"] == "template"
    data = client.post(f"/api/v1/works/{work_id}/explain").json()
    assert data["engine"] == "template" and data["fallback_reason"] == "server_model_not_configured"
    assert data["explanation"]["summary"]


def test_server_model_used_validated_and_cached(client, work_id, monkeypatch):
    _settings(monkeypatch, gemma_api_key="k", gemma_simulated=False)
    calls = []
    monkeypatch.setattr(explain, "call_server_model", lambda prompt: calls.append(prompt) or json.dumps(GOOD))
    assert client.get("/api/v1/health").json()["explain_engine"] == "server"
    first = client.post(f"/api/v1/works/{work_id}/explain").json()
    assert first["engine"] == "server" and first["explanation"]["summary"].startswith("Puente peatonal")
    second = client.post(f"/api/v1/works/{work_id}/explain").json()
    assert second["engine"] == "server" and len(calls) == 1  # misma obra sin cambios -> caché


def test_server_model_retries_then_falls_back(client, work_id, monkeypatch):
    _settings(monkeypatch, gemma_api_key="k", gemma_simulated=False)
    db = SessionLocal()
    db.query(explain.WorkExplanation).delete()
    db.commit()
    db.close()
    bad = json.dumps({**GOOD, "summary": "Hubo robo de materiales."})
    calls = []
    monkeypatch.setattr(explain, "call_server_model", lambda prompt: calls.append(1) or bad)
    data = client.post(f"/api/v1/works/{work_id}/explain").json()
    assert len(calls) == 2 and data["engine"] == "template" and data["fallback_reason"] == "forbidden_terms"

    def boom(prompt):
        raise TimeoutError("timeout")
    monkeypatch.setattr(explain, "call_server_model", boom)
    data = client.post(f"/api/v1/works/{work_id}/explain").json()
    assert data["engine"] == "template" and data["fallback_reason"] == "upstream_unavailable"


def test_not_found(client):
    assert client.get("/api/v1/works/w_nada/explain-context").status_code == 404
    assert client.post("/api/v1/works/w_nada/explain").status_code == 404


def test_post_gemma_retries_overload(monkeypatch):
    import httpx
    from app.services import gemma

    monkeypatch.setattr(gemma.time, "sleep", lambda s: None)
    codes = iter([503, 429, 200])

    def handler(request):
        assert "key=" not in str(request.url) and request.headers["x-goog-api-key"] == "k"
        code = next(codes)
        return httpx.Response(code, json={"ok": True} if code == 200 else {"error": {}})

    with httpx.Client(transport=httpx.MockTransport(handler)) as c:
        assert gemma.post_gemma(c, "https://x/models/m:generateContent", "k", {}) == {"ok": True}
    codes = iter([503, 503, 503])
    with httpx.Client(transport=httpx.MockTransport(handler)) as c:
        with pytest.raises(httpx.HTTPStatusError):
            gemma.post_gemma(c, "https://x/models/m:generateContent", "k", {})


def test_year_filter(client):
    db = SessionLocal()
    try:
        def mk(name, status, start, end):
            w = Work(name=name, district="Ate", entity="MUNI", geo_quality="valid", lat=-12.03, lon=-76.92)
            w.name_normalized = normalize_text(name)
            refresh_work_search_fields(w)
            db.add(w)
            db.flush()
            snap = Snapshot(work_id=w.id, status=status, start_date=start, end_date=end, source_id="src_test",
                            hash=f"h_{name}")
            db.add(snap)
            db.flush()
            apply_snapshot_to_work(w, snap)
            return w.id
        old = mk("Anio vieja culminada", "culminada", date(2013, 1, 1), date(2014, 6, 1))
        new = mk("Anio nueva culminada", "culminada", date(2024, 1, 1), date(2025, 3, 1))
        open_ = mk("Anio vigente sin fin", "en_ejecucion", date(2016, 1, 1), None)
        nodate = mk("Anio por iniciar sin fechas", "por_iniciar", None, None)
        db.commit()
    finally:
        db.close()

    def ids(qs):
        return {i["id"] for i in client.get(f"/api/v1/works/map?q=anio&{qs}").json()["items"]}
    assert ids("year_from=2024") == {new, open_, nodate}
    assert ids("year_to=2014") == {old, nodate}  # la vigente empezó en 2016
    assert ids("year_from=2019&year_to=2020") == {open_, nodate}
    assert client.get("/api/v1/works?q=anio&year_from=2024").json()["total"] == 3
    assert client.get("/api/v1/works/map?year_from=2026&year_to=2020").status_code == 422
