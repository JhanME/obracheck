import io
import json
from datetime import date, timedelta

import pytest
from fastapi.testclient import TestClient
from PIL import Image

from app.config import get_settings
from app.database import Base, SessionLocal, engine
from app.main import app
from app.models import Extension, Snapshot, Work
from app.services.event_engine import evaluate_deadlines_for_work
from app.utils import lima_today


def _make_png_bytes() -> bytes:
    img = Image.new("RGB", (64, 64), color=(120, 180, 220))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


@pytest.fixture(scope="module")
def client():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    with TestClient(app) as c:
        yield c


def test_health_and_catalogs(client: TestClient):
    r = client.get("/api/v1/health")
    assert r.status_code == 200
    data = r.json()
    assert data["status"] == "ok"
    assert data["gemma_available"] is True

    r_dist = client.get("/api/v1/catalogs/districts")
    assert r_dist.status_code == 200
    assert len(r_dist.json()["items"]) > 0

    r_cat = client.get("/api/v1/catalogs/alert-categories")
    assert len(r_cat.json()["items"]) == 11

    r_obs = client.get("/api/v1/catalogs/observations")
    assert len(r_obs.json()["items"]) == 12


def test_t01_t02_t03_works_map_and_nulls(client: TestClient):
    # T01: radio cambia y filtra
    r_map_2 = client.get("/api/v1/works/map?lat=-11.985&lon=-77.003&radius_km=2")
    assert r_map_2.status_code == 200
    data_2 = r_map_2.json()
    assert len(data_2["items"]) >= 1
    # T02: coordenada inválida excluida del mapa
    assert data_2["excluded_unlocated"] >= 1
    ids_map = {item["id"] for item in data_2["items"]}

    r_all = client.get("/api/v1/works?q=sin coordenadas validas")
    assert r_all.status_code == 200
    invalid_works = r_all.json()["items"]
    assert len(invalid_works) == 1
    assert invalid_works[0]["geo_quality"] == "invalid"
    assert invalid_works[0]["id"] not in ids_map

    # T03: avance faltante -> null, nunca 0
    r_null = client.get("/api/v1/works?q=2045 Los Olivos")
    assert r_null.status_code == 200
    w_id = r_null.json()["items"][0]["id"]
    r_detail = client.get(f"/api/v1/works/{w_id}")
    assert r_detail.status_code == 200
    assert r_detail.json()["current_snapshot"]["physical_actual"] is None


def test_t04_extension_prevents_false_a05(client: TestClient):
    db = SessionLocal()
    try:
        work = Work(
            cui="9990001",
            name="Obra con ampliación T04",
            name_normalized="obra con ampliacion t04",
            district="Miraflores",
            geo_quality="valid",
            lat=-12.119,
            lon=-77.029,
        )
        db.add(work)
        db.flush()
        yesterday = lima_today() - timedelta(days=1)
        snap = Snapshot(
            work_id=work.id,
            status="en_ejecucion",
            end_date=yesterday,
            source_id="src_test",
            hash="hash_t04",
        )
        db.add(snap)
        db.add(
            Extension(
                work_id=work.id,
                days=30,
                new_end_date=lima_today() + timedelta(days=30),
                source_id="src_test",
            )
        )
        db.flush()
        evs = evaluate_deadlines_for_work(db, work, snap)
        assert all(e.type != "A05" for e in evs)
        db.commit()
    finally:
        db.close()


def test_t05_t06_subscription_dedup_and_inbox(client: TestClient):
    # Obtener obra de SJL
    r_w = client.get("/api/v1/works?district=San Juan de Lurigancho")
    w_id = r_w.json()["items"][0]["id"]

    # Seguir obra + tener distrito SJL activo -> coincide por follow y district
    r_follow = client.post(f"/api/v1/works/{w_id}/follow")
    assert r_follow.status_code == 200
    assert r_follow.json()["following"] is True

    r_sub = client.put(
        "/api/v1/me/subscription",
        json={
            "enabled": True,
            "follow_enabled": True,
            "work_ids": [w_id],
            "radius_enabled": False,
            "radius_km": 2,
            "districts_enabled": True,
            "districts": ["San Juan de Lurigancho"],
            "categories": ["A03", "A06"],
            "channels": ["push"],
            "frequency": "immediate",
        },
    )
    assert r_sub.status_code == 200

    # Simular evento A03 (paralizada)
    r_sim = client.post(
        "/api/v1/admin/simulate-event",
        headers={"X-Admin-Key": get_settings().admin_key},
        json={"work_id": w_id, "changes": {"status": "paralizada"}, "note": "Test T05"},
    )
    assert r_sim.status_code == 200
    evt_ids = [e["id"] for e in r_sim.json()["events_created"] if e["type"] == "A03"]
    assert len(evt_ids) == 1

    # T06: Bandeja solo categoría e ícono, sin textos largos
    r_inbox = client.get("/api/v1/notifications")
    assert r_inbox.status_code == 200
    items = r_inbox.json()["items"]
    a03_notifs = [n for n in items if n["category"] == "A03" and n["work_id"] == w_id]
    # T05: exactamente 1 notificación en inbox aunque coincidió por follow y district
    assert len(a03_notifs) == 1
    notif_id = a03_notifs[0]["id"]
    assert "what_changed" not in a03_notifs[0]

    # Detalle sí trae fuentes y matched_by
    r_det = client.get(f"/api/v1/notifications/{notif_id}")
    assert r_det.status_code == 200
    det = r_det.json()
    assert set(det["matched_by"]) == {"follow", "district"}
    assert len(det["sources"]) >= 1

    r_patch = client.patch(f"/api/v1/notifications/{notif_id}", json={"read": True})
    assert r_patch.status_code == 200
    assert r_patch.json()["read_at"] is not None


def test_t07_t08_t09_t12_evidence_and_analysis(client: TestClient):
    r_w = client.get("/api/v1/works?q=Miraflores")
    w_id = r_w.json()["items"][0]["id"]
    png = _make_png_bytes()

    # T07: obra cercada -> insufficient
    r_ev1 = client.post(
        "/api/v1/evidence",
        data={
            "work_id": w_id,
            "captured_at": "2026-12-12T15:20:00Z",
            "observations": json.dumps(["OBS07", "OBS12"]),
            "notes": "Cercada con calaminas",
        },
        files={"photo": ("foto.png", png, "image/png")},
    )
    assert r_ev1.status_code == 201
    ev1_id = r_ev1.json()["id"]

    # T12: otro usuario no puede acceder a evidencia ajena
    r_forbidden = client.get(f"/api/v1/evidence/{ev1_id}", headers={"X-User-Id": "u_intruso"})
    assert r_forbidden.status_code == 403

    r_an1 = client.post(f"/api/v1/evidence/{ev1_id}/analyze")
    assert r_an1.status_code == 202
    an1_id = r_an1.json()["analysis_id"]

    r_res1 = client.get(f"/api/v1/analyses/{an1_id}")
    assert r_res1.status_code == 200
    res1 = r_res1.json()
    assert res1["status"] == "done"
    assert res1["result"] == "insufficient"
    # T08: observaciones y notas llegaron
    assert res1["observations_used"] == ["OBS07", "OBS12"]
    assert res1["notes_used"] is True

    # T09: ausencia de trabajadores (OBS05) != paralizada
    r_ev2 = client.post(
        "/api/v1/evidence",
        data={
            "work_id": w_id,
            "captured_at": "2026-12-12T15:25:00Z",
            "observations": json.dumps(["OBS05"]),
            "notes": "No veo obreros hoy",
        },
        files={"photo": ("foto2.png", png, "image/png")},
    )
    assert r_ev2.status_code == 201
    ev2_id = r_ev2.json()["id"]
    an2_id = client.post(f"/api/v1/evidence/{ev2_id}/analyze").json()["analysis_id"]
    res2 = client.get(f"/api/v1/analyses/{an2_id}").json()
    assert res2["status"] == "done"
    assert "no permite inferir paralización" in res2["summary"].lower()


def test_t10_gemma_failure_does_not_invent(client: TestClient, monkeypatch):
    from app.config import Settings

    monkeypatch.setattr(
        "app.services.gemma.get_settings",
        lambda: Settings(gemma_api_key="", gemma_simulated=False),
    )

    r_w = client.get("/api/v1/works?q=Miraflores")
    w_id = r_w.json()["items"][0]["id"]
    png = _make_png_bytes()

    r_ev = client.post(
        "/api/v1/evidence",
        data={
            "work_id": w_id,
            "captured_at": "2026-12-12T15:30:00Z",
            "observations": json.dumps(["OBS01"]),
        },
        files={"photo": ("foto3.png", png, "image/png")},
    )
    ev_id = r_ev.json()["id"]
    an_id = client.post(f"/api/v1/evidence/{ev_id}/analyze").json()["analysis_id"]
    res = client.get(f"/api/v1/analyses/{an_id}").json()
    assert res["status"] == "failed"
    assert res["result"] is None
    assert res["summary"] is None
    assert res["error"]["code"] == "upstream_unavailable"


def test_t11_report_draft_edit_confirm_and_pdf(client: TestClient):
    r_w = client.get("/api/v1/works?q=Miraflores")
    w_id = r_w.json()["items"][0]["id"]
    evs = client.get(f"/api/v1/evidence?work_id={w_id}").json()["items"]
    ev_id = evs[0]["id"]

    r_rep = client.post(
        "/api/v1/reports",
        json={"work_id": w_id, "evidence_ids": [ev_id]},
    )
    assert r_rep.status_code == 201
    rep_id = r_rep.json()["id"]
    assert r_rep.json()["status"] == "draft"

    # Editar borrador
    r_edit = client.patch(
        f"/api/v1/reports/{rep_id}",
        json={"fields": {"facts": "Hecho editado por el ciudadano para verificación."}},
    )
    assert r_edit.status_code == 200
    assert "editado" in r_edit.json()["fields"]["facts"]

    # PDF antes de confirmar -> 409
    r_pdf_early = client.get(f"/api/v1/reports/{rep_id}/pdf")
    assert r_pdf_early.status_code == 409

    # Confirmar y descargar PDF
    r_conf = client.post(f"/api/v1/reports/{rep_id}/confirm")
    assert r_conf.status_code == 200
    assert r_conf.json()["status"] == "confirmed"

    r_pdf = client.get(f"/api/v1/reports/{rep_id}/pdf")
    assert r_pdf.status_code == 200
    assert r_pdf.headers["content-type"] == "application/pdf"
    assert r_pdf.content.startswith(b"%PDF")
